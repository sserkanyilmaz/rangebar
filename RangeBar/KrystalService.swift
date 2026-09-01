import Foundation

/// Krystal indexes the same Uniswap V3/V4 positions as the Uniswap gateway but stays
/// current with the chain, so it is the primary EVM source. Its results are mapped onto
/// `UniswapPosition` and merged with the gateway's, which still covers the chains Krystal
/// does not index.
final class KrystalService {
    static let shared = KrystalService()

    /// Chains Krystal indexes LP positions for, from `/all/v1/lp_explorer/configs`.
    static let supportedChainIds = [1, 10, 56, 137, 999, 4663, 8453, 42161, 43114]

    private let endpoint = "https://api.krystal.app/all/v1/lp/userPositions"

    func fetchPositions(owner: String) async throws -> [UniswapPosition] {
        var components = URLComponents(string: endpoint)!
        components.queryItems = [
            URLQueryItem(name: "addresses", value: owner),
            URLQueryItem(name: "chainIds", value: Self.supportedChainIds.map(String.init).joined(separator: ",")),
            URLQueryItem(name: "positionStatus", value: "open"),
            URLQueryItem(name: "limit", value: "100")
        ]

        var request = URLRequest(url: components.url!)
        request.timeoutInterval = 20

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw KrystalError.badResponse((response as? HTTPURLResponse)?.statusCode)
        }

        let decoded = try JSONDecoder().decode(KrystalPositionsResponse.self, from: data)

        var result: [UniswapPosition] = []
        for dto in decoded.positions {
            guard let position = dto.toPosition() else { continue }
            let marketData = try? await DexScreenerService.shared.marketData(
                chainId: position.chainId,
                poolId: position.poolId
            )
            result.append(position.withMarketData(marketData))
        }
        return result
    }
}

enum KrystalError: LocalizedError {
    case badResponse(Int?)

    var errorDescription: String? {
        switch self {
        case .badResponse(let status):
            return "Krystal request failed (HTTP \(status.map(String.init) ?? "unknown"))."
        }
    }
}

private struct KrystalPositionsResponse: Decodable {
    let positions: [KrystalPositionDTO]

    private enum CodingKeys: String, CodingKey { case positions }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        positions = try container.decodeIfPresent([KrystalPositionDTO].self, forKey: .positions) ?? []
    }
}

private struct KrystalPositionDTO: Decodable {
    let chainId: Int
    let tokenId: String
    let status: String
    let minPrice: Double
    let maxPrice: Double
    let apr: Double?
    let currentPositionValue: Double?
    let currentAmounts: [KrystalTokenAmount]?
    let feePending: [KrystalTokenAmount]?
    let pool: KrystalPool

    func toPosition() -> UniswapPosition? {
        let amounts = (currentAmounts?.count ?? 0) >= 2 ? (currentAmounts ?? []) : (pool.tokenAmounts ?? [])
        guard amounts.count >= 2 else { return nil }

        let token0 = amounts[0].token
        let token1 = amounts[1].token
        let fees = feePending ?? []

        // Krystal reports the range as prices; the UI and the market-cap range work in ticks.
        // price = 1.0001^tick * 10^(decimals0 - decimals1)
        let decimalShift = Double(token1.decimals - token0.decimals)
        func tick(_ price: Double) -> Int {
            guard price > 0, price.isFinite else { return 0 }
            let value = (log(price) + decimalShift * log(10)) / log(1.0001)
            guard value.isFinite else { return 0 }
            // Uniswap's usable tick range; keeps full-range positions from overflowing.
            return Int(value.rounded().clamped(to: -887272...887272))
        }

        return UniswapPosition(
            chainId: chainId,
            protocolVersion: Self.protocolVersion(for: pool.projectKey),
            tokenId: tokenId,
            poolId: pool.id,
            token0: token0.asUniswapToken(chainId: chainId),
            token1: token1.asUniswapToken(chainId: chainId),
            tickLower: tick(minPrice),
            tickUpper: tick(maxPrice),
            currentTick: tick(pool.price ?? 0),
            amount0: amounts[0].amount,
            amount1: amounts[1].amount,
            feeAmount0: fees.amount(matching: token0.address),
            feeAmount1: fees.amount(matching: token1.address),
            valueUsd: currentPositionValue ?? 0,
            uncollectedFeesUsd: fees.reduce(0) { $0 + $1.usdValue },
            apr: apr,
            status: status.uppercased() == "IN_RANGE" ? "POSITION_STATUS_IN_RANGE" : "POSITION_STATUS_OUT_OF_RANGE",
            marketData: nil
        )
    }

    /// Only real Uniswap positions get the Uniswap status strings, so that position links
    /// and the merge with the Uniswap gateway stay correct for every other protocol.
    private static func protocolVersion(for projectKey: String?) -> String {
        switch projectKey {
        case "uniswapv4": return "PROTOCOL_VERSION_V4"
        case "uniswapv3": return "PROTOCOL_VERSION_V3"
        default: return "KRYSTAL_\((projectKey ?? "unknown").uppercased())"
        }
    }
}

private struct KrystalPool: Decodable {
    let id: String
    let price: Double?
    let projectKey: String?
    let tokenAmounts: [KrystalTokenAmount]?
}

private struct KrystalTokenAmount: Decodable {
    let token: KrystalToken
    let balance: String?
    let quotes: KrystalQuotes?

    var amount: Double {
        guard let raw = Double(balance ?? "0") else { return 0 }
        return raw / pow(10, Double(token.decimals))
    }

    var usdValue: Double { quotes?.usd?.value ?? 0 }
}

private struct KrystalToken: Decodable {
    let address: String
    let symbol: String
    let name: String
    let decimals: Int

    func asUniswapToken(chainId: Int) -> UniswapToken {
        UniswapToken(chainId: chainId, address: address, symbol: symbol, decimals: decimals, name: name)
    }
}

private struct KrystalQuotes: Decodable {
    let usd: KrystalQuote?
}

private struct KrystalQuote: Decodable {
    let value: Double?
}

private extension Array where Element == KrystalTokenAmount {
    func amount(matching address: String) -> Double {
        first { $0.token.address.lowercased() == address.lowercased() }?.amount ?? 0
    }
}

private extension Double {
    func clamped(to range: ClosedRange<Double>) -> Double {
        Swift.min(Swift.max(self, range.lowerBound), range.upperBound)
    }
}
