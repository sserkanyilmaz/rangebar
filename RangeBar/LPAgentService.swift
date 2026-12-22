import Foundation
import Observation

class LPAgentService {
    static let shared = LPAgentService()

    private let baseURL = "https://api.lpagent.io/open-api/v1"

    func fetchOpenPositions(owner: String) async throws -> [Position] {
        guard let apiKey = APIKeyStore.apiKey else {
            throw LPAgentError.missingAPIKey
        }

        var components = URLComponents(string: "\(baseURL)/lp-positions/opening")!
        components.queryItems = [URLQueryItem(name: "owner", value: owner)]

        var request = URLRequest(url: components.url!)
        request.setValue(apiKey, forHTTPHeaderField: "x-api-key")
        request.timeoutInterval = 15

        let (data, urlResponse) = try await URLSession.shared.data(for: request)
        if let http = urlResponse as? HTTPURLResponse, http.statusCode == 429 {
            throw LPAgentError.rateLimited
        }
        guard let response = try? JSONDecoder().decode(PositionDTOResponse.self, from: data) else {
            // A rate-limited reply can also arrive as 200 with an error body and no `data` field.
            let body = String(data: data.prefix(300), encoding: .utf8)?.lowercased() ?? ""
            if body.contains("limit") || body.contains("too many") { throw LPAgentError.rateLimited }
            throw LPAgentError.badResponse((urlResponse as? HTTPURLResponse)?.statusCode)
        }
        return response.data.map { $0.toPosition() }
    }
}

enum LPAgentError: LocalizedError {
    case missingAPIKey
    case rateLimited
    case badResponse(Int?)

    var errorDescription: String? {
        switch self {
        case .missingAPIKey:
            return "Set LPAgent API key in Settings."
        case .rateLimited:
            return "rate limited, retrying next refresh"
        case .badResponse(let status):
            return "unexpected response (HTTP \(status.map(String.init) ?? "?"))"
        }
    }
}

@Observable
@MainActor
class PositionStore {
    var wallets: [WalletConfig] = []
    var positionsByWallet: [UUID: [Position]] = [:]
    var uniswapPositionsByWallet: [UUID: [UniswapPosition]] = [:]
    var isLoading = false
    var lastUpdated: Date?
    var errorMessage: String?

    /// Wallets whose LPAgent data could not be loaded yet, so an empty list does not mean "no positions".
    var walletsMissingData: Set<UUID> = []

    /// Last good LPAgent result per wallet address, shown while LPAgent is failing or rate limited.
    private var lastLPAgentPositions: [String: [Position]] = [:]
    private var refreshTask: Task<Void, Never>?
    private let walletsKey = "walletConfigs"

    init() {
        loadWallets()
        Task { await refresh() }
        startAutoRefresh()
    }

    func positions(for wallet: WalletConfig) -> [Position] {
        positionsByWallet[wallet.id] ?? []
    }

    func uniswapPositions(for wallet: WalletConfig) -> [UniswapPosition] {
        uniswapPositionsByWallet[wallet.id] ?? []
    }

    func saveWallets(_ newWallets: [WalletConfig]) {
        wallets = newWallets
            .map { wallet in
                var cleaned = wallet
                cleaned.name = wallet.name.trimmingCharacters(in: .whitespacesAndNewlines)
                cleaned.address = wallet.address.trimmingCharacters(in: .whitespacesAndNewlines)
                return cleaned
            }
            .filter { !$0.address.isEmpty }

        if let data = try? JSONEncoder().encode(wallets) {
            UserDefaults.standard.set(data, forKey: walletsKey)
        }

        let validIDs = Set(wallets.map(\.id))
        positionsByWallet = positionsByWallet.filter { validIDs.contains($0.key) }
        uniswapPositionsByWallet = uniswapPositionsByWallet.filter { validIDs.contains($0.key) }
        Task { await refresh() }
    }

    func refresh() async {
        isLoading = true
        errorMessage = nil
        var errors: [String] = []
        var completedRequest = false

        for wallet in wallets where !wallet.address.isEmpty {
            do {
                switch wallet.resolvedNetwork {
                case .solana:
                    var merged: [String: Position] = [:]
                    var sourceSucceeded = false

                    do {
                        let lpAgent = try await LPAgentService.shared.fetchOpenPositions(owner: wallet.address)
                        for position in lpAgent { merged[position.id] = position }
                        lastLPAgentPositions[wallet.address] = lpAgent
                        walletsMissingData.remove(wallet.id)
                        sourceSucceeded = true
                    } catch LPAgentError.missingAPIKey {
                        // The key is optional: Hawksight covers Solana positions without one,
                        // so a missing key is not worth an error line in the UI.
                        walletsMissingData.remove(wallet.id)
                    } catch {
                        if let last = lastLPAgentPositions[wallet.address] {
                            for position in last { merged[position.id] = position }
                        } else {
                            walletsMissingData.insert(wallet.id)
                        }
                        errors.append("\(wallet.displayName) LPAgent: \(error.localizedDescription)")
                    }

                    do {
                        let hawksight = try await HawksightService.shared.fetchOpenPositions(owner: wallet.address)
                        // Hawksight wins duplicate IDs because it carries real bin distribution
                        // and deposit/claimed-fee based economic PnL.
                        for position in hawksight { merged[position.id] = position }
                        sourceSucceeded = true
                    } catch {
                        errors.append("\(wallet.displayName) Hawksight: \(error.localizedDescription)")
                    }

                    if sourceSucceeded {
                        positionsByWallet[wallet.id] = await MeteoraChainService.shared
                            .addingLiquidityShape(to: merged.values.sorted { $0.value > $1.value })
                        uniswapPositionsByWallet.removeValue(forKey: wallet.id)
                        completedRequest = true
                    }
                case .evm:
                    var merged: [String: UniswapPosition] = [:]
                    var krystalSucceeded = false
                    var sourceSucceeded = false

                    do {
                        // Krystal indexes in real time; the Uniswap gateway can run hours behind
                        // and then both hides new positions and keeps closed ones alive.
                        for position in try await KrystalService.shared.fetchPositions(owner: wallet.address) {
                            merged[position.id] = position
                        }
                        krystalSucceeded = true
                        sourceSucceeded = true
                    } catch {
                        errors.append("\(wallet.displayName) Krystal: \(error.localizedDescription)")
                    }

                    let gatewayChains = krystalSucceeded
                        ? UniswapService.chainIds.filter { !KrystalService.supportedChainIds.contains($0) }
                        : UniswapService.chainIds

                    do {
                        for position in try await UniswapService.shared.fetchPositions(owner: wallet.address, chainIds: gatewayChains)
                        where merged[position.id] == nil {
                            merged[position.id] = position
                        }
                        sourceSucceeded = true
                    } catch {
                        errors.append("\(wallet.displayName) Uniswap: \(error.localizedDescription)")
                    }

                    if sourceSucceeded {
                        uniswapPositionsByWallet[wallet.id] = merged.values.sorted { $0.valueUsd > $1.valueUsd }
                        positionsByWallet.removeValue(forKey: wallet.id)
                        completedRequest = true
                    }
                }
            } catch {
                errors.append("\(wallet.displayName): \(error.localizedDescription)")
            }
        }

        if completedRequest || wallets.isEmpty {
            lastUpdated = Date()
        }
        errorMessage = errors.isEmpty ? nil : errors.joined(separator: " · ")
        isLoading = false
    }

    private func loadWallets() {
        if let data = UserDefaults.standard.data(forKey: walletsKey),
           let saved = try? JSONDecoder().decode([WalletConfig].self, from: data) {
            wallets = saved
        } else {
            wallets = []
        }
    }

    private func startAutoRefresh() {
        refreshTask?.cancel()
        refreshTask = Task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(60))
                await refresh()
            }
        }
    }
}
