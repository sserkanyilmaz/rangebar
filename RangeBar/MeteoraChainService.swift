import Foundation

/// Reads per-bin liquidity straight from Meteora DLMM position accounts.
/// LPAgent only returns the lower, upper and active bins, and Hawksight only knows its own users,
/// so for every other position the chain is the only source of the real liquidity shape.
actor MeteoraChainService {
    static let shared = MeteoraChainService()

    private let endpoints = [
        URL(string: "https://api.mainnet-beta.solana.com")!,
        URL(string: "https://solana-rpc.publicnode.com")!
    ]
    /// Last known shapes, so a failed RPC call does not flatten the bars.
    private var cache: [String: DLMMPositionAccount] = [:]

    /// Fills in `bins` and the exact range for DLMM positions whose source had no distribution.
    func addingLiquidityShape(to positions: [Position]) async -> [Position] {
        let ids = positions.filter(\.needsLiquidityShape).map(\.id)
        guard !ids.isEmpty else { return positions }

        for start in stride(from: 0, to: ids.count, by: 100) {
            let chunk = Array(ids[start..<min(start + 100, ids.count)])
            for endpoint in endpoints {
                guard let accounts = try? await fetchAccounts(chunk, from: endpoint) else { continue }
                for (id, account) in zip(chunk, accounts) {
                    if let account { cache[id] = account }
                }
                break
            }
        }

        return positions.map { position in
            guard position.needsLiquidityShape, let account = cache[position.id] else { return position }
            var updated = position
            updated.tickLower = account.lowerBin
            updated.tickUpper = account.upperBin
            updated.bins = account.shares.enumerated().map { offset, share in
                BinInfo(binId: account.lowerBin + offset, binXAmount: nil, binYAmount: nil,
                        positionXAmount: nil, positionYAmount: nil, positionLiquidity: String(share))
            }
            return updated
        }
    }

    private func fetchAccounts(_ ids: [String], from endpoint: URL) async throws -> [DLMMPositionAccount?] {
        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.timeoutInterval = 10
        request.setValue("application/json", forHTTPHeaderField: "content-type")
        request.httpBody = try JSONSerialization.data(withJSONObject: [
            "jsonrpc": "2.0", "id": 1, "method": "getMultipleAccounts",
            "params": [ids, ["encoding": "base64"]]
        ] as [String: Any])

        let (data, _) = try await URLSession.shared.data(for: request)
        let accounts = try JSONDecoder().decode(RPCResponse.self, from: data).result.value
        guard accounts.count == ids.count else { throw URLError(.cannotParseResponse) }
        return accounts.map { account in
            guard let account, account.owner == DLMMPositionAccount.programId,
                  let raw = account.data.first.flatMap({ Data(base64Encoded: $0) }) else { return nil }
            return DLMMPositionAccount(data: raw)
        }
    }

    private struct RPCResponse: Decodable {
        struct Result: Decodable { let value: [Account?] }
        struct Account: Decodable { let owner: String; let data: [String] }
        let result: Result
    }
}

/// Meteora DLMM `PositionV2`. The first 70 bins' shares are a u128 array in the fixed part;
/// wider positions append one 112-byte record per extra bin, starting with that bin's share.
nonisolated struct DLMMPositionAccount {
    static let programId = "LBUZKhRxPF3XUpBCjp4YzTKgLccjZhTSDM9YuVaPwxo"
    private static let discriminator: [UInt8] = [0x75, 0xb0, 0xd4, 0xc7, 0xf5, 0xb4, 0x85, 0xb6]
    private static let sharesOffset = 72
    private static let fixedBins = 70
    private static let lowerBinOffset = 7912
    private static let fixedSize = 8120
    private static let extraBinSize = 112

    let lowerBin: Int
    let upperBin: Int
    let shares: [Double]

    init?(data: Data) {
        let bytes = [UInt8](data)
        guard bytes.count >= Self.fixedSize, Array(bytes[0..<8]) == Self.discriminator else { return nil }

        func littleEndian(_ offset: Int, _ count: Int) -> UInt64 {
            (0..<count).reduce(0) { $0 | UInt64(bytes[offset + $1]) << UInt64(8 * $1) }
        }
        func bin(_ offset: Int) -> Int { Int(Int32(truncatingIfNeeded: littleEndian(offset, 4))) }

        let lower = bin(Self.lowerBinOffset), upper = bin(Self.lowerBinOffset + 4)
        let count = upper - lower + 1
        guard count > 0,
              bytes.count >= Self.fixedSize + max(count - Self.fixedBins, 0) * Self.extraBinSize else { return nil }

        lowerBin = lower
        upperBin = upper
        shares = (0..<count).map { i in
            let offset = i < Self.fixedBins
                ? Self.sharesOffset + 16 * i
                : Self.fixedSize + Self.extraBinSize * (i - Self.fixedBins)
            return Double(littleEndian(offset, 8)) + Double(littleEndian(offset + 8, 8)) * 0x1p64
        }
    }
}
