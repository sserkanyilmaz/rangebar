import SwiftUI
import AppKit

struct ContentView: View {
    @Environment(PositionStore.self) var store
    /// false only for `--snapshot`: ImageRenderer cannot draw ScrollView content.
    var scrolls = true

    var body: some View {
        let totalPositions = store.wallets.reduce(0) {
            $0 + store.positions(for: $1).count + store.uniswapPositions(for: $1).count
        }
        let useWide = totalPositions > 3
        // The menu bar window never grows past the screen; the card list scrolls instead.
        let maxHeight = (NSScreen.main?.visibleFrame.height ?? 900) - 60

        VStack(alignment: .leading, spacing: 8) {
            if store.wallets.isEmpty {
                ContentUnavailableView("No wallets", systemImage: "wallet.pass", description: Text("Add a wallet from Settings. The LPAgent API key is optional and only adds Solana data."))
                    .frame(height: 120)
            } else {
                if scrolls {
                    ScrollView(.vertical) { sections(useWide: useWide) }
                        .scrollIndicators(.automatic)
                        .frame(maxHeight: maxHeight - 40)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    sections(useWide: useWide)
                }
            }
            BottomBar()
        }
        .padding(12)
        .frame(width: useWide ? 700 : 350)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private func sections(useWide: Bool) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(store.wallets) { wallet in
                if wallet.resolvedNetwork == .evm {
                    UniswapWalletSection(name: wallet.displayName,
                                         positions: store.uniswapPositions(for: wallet),
                                         twoColumn: useWide)
                } else {
                    WalletSection(name: wallet.displayName,
                                  positions: store.positions(for: wallet),
                                  showBins: true,
                                  dataMissing: store.walletsMissingData.contains(wallet.id),
                                  meteoraBase: wallet.linkMode.baseURL,
                                  twoColumn: useWide)
                }
            }
        }
    }
}

/// Two independent columns (items alternate left/right), so a short card
/// does not leave a gap next to a tall one the way grid rows do.
struct TwoColumn<Item: Identifiable, Card: View>: View {
    let items: [Item]
    @ViewBuilder let card: (Item) -> Card

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            ForEach(0..<2, id: \.self) { column in
                VStack(spacing: 8) {
                    ForEach(Array(items.enumerated()).filter { $0.offset % 2 == column }, id: \.element.id) {
                        card($0.element)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .top)
            }
        }
    }
}

// MARK: - Wallet Section

struct WalletSection: View {
    let name: String
    let positions: [Position]
    let showBins: Bool
    var dataMissing = false
    let meteoraBase: String
    let twoColumn: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(name)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.secondary)
                .tracking(2)
                .padding(.leading, 2)

            if positions.isEmpty {
                Text(dataMissing ? "Couldn't load positions, retrying" : "No open positions")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
            } else if twoColumn {
                TwoColumn(items: positions) { pos in
                    PositionCard(position: pos, showBins: showBins, meteoraBase: meteoraBase)
                }
            } else {
                ForEach(positions) { pos in
                    PositionCard(position: pos, showBins: showBins, meteoraBase: meteoraBase)
                }
            }
        }
    }
}

struct UniswapWalletSection: View {
    let name: String
    let positions: [UniswapPosition]
    let twoColumn: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(name)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.secondary)
                .tracking(2)
                .padding(.leading, 2)

            if positions.isEmpty {
                Text("No open positions")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
            } else if twoColumn {
                TwoColumn(items: positions) { UniswapPositionCard(position: $0) }
            } else {
                ForEach(positions) { UniswapPositionCard(position: $0) }
            }
        }
    }
}

struct UniswapPositionCard: View {
    let position: UniswapPosition

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Circle()
                    .fill(position.inRange ? Color.green : Color.red)
                    .frame(width: 7, height: 7)
                Button {
                    if let url = position.appURL { NSWorkspace.shared.open(url) }
                } label: {
                    Text(position.pairName)
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(.primary)
                        .underline(color: .primary.opacity(0.3))
                }
                .buttonStyle(.plain)
                .disabled(position.appURL == nil)
                Spacer()
                Text(formatUSD(position.valueUsd))
                    .font(.system(size: 13, weight: .semibold, design: .monospaced))
            }

            Divider().opacity(0.3)

            HStack(spacing: 0) {
                Label_("Pos")
                Text("\(formatToken(position.amount0)) \(position.token0.symbol)")
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(.secondary)
                Text("  +  ").foregroundStyle(.tertiary)
                Text("\(formatToken(position.amount1)) \(position.token1.symbol)")
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(.secondary)
            }

            HStack(spacing: 0) {
                Label_("Fee")
                Text(formatUSD(position.uncollectedFeesUsd))
                    .font(.system(size: 12, weight: .semibold, design: .monospaced))
                    .foregroundStyle(.yellow)
                Spacer()
                if let apr = position.apr {
                    Text("APR \(String(format: "%.1f%%", apr))")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.secondary)
                }
            }

            HStack(spacing: 0) {
                Label_("Ticks")
                Text("\(position.tickLower)  –  \(position.tickUpper)   ▸  \(position.currentTick)")
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(.secondary)
            }

            Divider().opacity(0.3)
            UniswapMarketCapRangeView(position: position)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 8)
                .fill(Color.primary.opacity(0.04))
                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color.primary.opacity(0.08)))
        )
    }
}

struct UniswapMarketCapRangeView: View {
    let position: UniswapPosition

    private var markerColor: Color { position.inRange ? .green : .red }

    var body: some View {
        VStack(spacing: 6) {
            if let range = position.marketCapRange {
                HStack {
                    Text(formatCompactUSD(range.lower))
                    Spacer()
                    Text("MCAP \(formatCompactUSD(range.current))")
                        .foregroundStyle(.primary)
                    Spacer()
                    Text(formatCompactUSD(range.upper))
                }
                .font(.system(size: 9, weight: .medium, design: .monospaced))
                .foregroundStyle(.secondary)
            }

            GeometryReader { proxy in
                let raw = position.marketCapRangePercent
                let markerX = min(max(raw, 0), 1) * proxy.size.width

                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(Color.secondary.opacity(0.18))
                        .frame(height: 8)
                    Capsule()
                        .fill(Color.green.opacity(position.inRange ? 0.55 : 0.25))
                        .frame(height: 8)
                    Rectangle()
                        .fill(markerColor)
                        .frame(width: 2, height: 18)
                        .offset(x: markerX - 1)
                }
                .frame(maxHeight: .infinity, alignment: .center)
            }
            .frame(height: 18)

            HStack {
                Text("LOWER")
                Spacer()
                Text(position.inRange ? "IN RANGE" : "OUT OF RANGE")
                    .foregroundStyle(markerColor)
                Spacer()
                Text("UPPER")
            }
            .font(.system(size: 8, weight: .semibold))
            .foregroundStyle(.tertiary)
        }
    }
}

enum RangeStatus {
    case inRange, out
    var color: Color {
        switch self {
        case .inRange: return .green
        case .out:     return Color(red: 1, green: 0.3, blue: 0.3)
        }
    }
}

// MARK: - Position Card

private let feeYellow = Color(red: 1, green: 0.85, blue: 0.3)
private let lossRed = Color(red: 1, green: 0.35, blue: 0.35)

struct PositionCard: View {
    let position: Position
    let showBins: Bool
    let meteoraBase: String

    var pnlColor: Color { position.pnl.value >= 0 ? .green : lossRed }
    var title: String { position.pairName.contains("/") ? position.pairName : "\(position.pairName)/\(position.tokenName1)" }

    /// Client-side range check — overrides API's inRange when activeBin drifts outside bounds
    var rangeStatus: RangeStatus {
        if position.isDAMM { return .inRange }
        let pct = position.activeBinPercent
        if !position.inRange || pct < 0 || pct > 1 { return .out }
        return .inRange
    }

    private var tag: String {
        if position.isDAMM { return "DAMM v2" }
        if position.protocolName?.lowercased().contains("pro") == true && position.strategyType == "Manual" { return "DLMM Pro" }
        return position.strategyType
    }

    private var linkURL: URL? {
        if let external = position.externalURL { return URL(string: external) }
        let base = position.isDAMM ? meteoraBase.replacingOccurrences(of: "/dlmm", with: "/dammv2") : meteoraBase
        return URL(string: "\(base)/\(position.pool)?referrer=portfolio")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // ── Header ──────────────────────────────────────────
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Circle()
                    .fill(rangeStatus.color)
                    .frame(width: 6, height: 6)
                    .alignmentGuide(.firstTextBaseline) { $0[.bottom] - 1 }

                Button {
                    if let url = linkURL { NSWorkspace.shared.open(url) }
                } label: {
                    Text(title)
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                }
                .buttonStyle(.plain)

                Text(tag)
                    .font(.system(size: 9, weight: .medium))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 4)
                    .padding(.vertical, 1)
                    .background(Color.secondary.opacity(0.12), in: RoundedRectangle(cornerRadius: 3))
                    .lineLimit(1)

                Spacer(minLength: 4)

                if position.valueNative > 0 {
                    Text("\(formatSOL(position.valueNative))◎")
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(.secondary)
                }
                Text(formatUSD(position.value))
                    .font(.system(size: 13, weight: .semibold, design: .monospaced))
            }
            .padding(.bottom, 6)

            // ── Stats ───────────────────────────────────────────
            VStack(alignment: .leading, spacing: 3) {
                rangeRow

                if position.amount0 > 0 || position.amount1 > 0 {
                    Row("Pos") {
                        pair(position.amount0, position.tokenName0, position.amount1, position.tokenName1,
                             color: .secondary)
                    }
                }

                Row("Fee") {
                    Text(formatUSD(position.unCollectedFee))
                        .fontWeight(.semibold)
                        .foregroundStyle(feeYellow)
                    if position.feeAmount0 > 0 || position.feeAmount1 > 0 {
                        Text("  ")
                        pair(position.feeAmount0, position.tokenName0, position.feeAmount1, position.tokenName1,
                             color: feeYellow.opacity(0.7))
                    }
                }

                if let invested = position.investedValue {
                    Row("Inv") {
                        Text(formatUSD(invested)).foregroundStyle(.secondary)
                        if let claimed = position.claimedFee {
                            Text("  claimed \(formatUSD(claimed))").foregroundStyle(feeYellow.opacity(0.8))
                        }
                    }
                }

                // USD and SOL PnL diverge whenever SOL moves, so both get a full line with their own %.
                Row("PnL $") {
                    Text("\(position.pnl.value >= 0 ? "+" : "")\(formatUSD(position.pnl.value))")
                        .fontWeight(.semibold)
                        .foregroundStyle(pnlColor)
                    Text("  \(formatPercent(position.pnl.percent))")
                        .foregroundStyle(pnlColor.opacity(0.8))
                }
                if let solVal = position.pnl.valueNative {
                    let c: Color = solVal >= 0 ? .green : lossRed
                    Row("PnL ◎") {
                        Text("\(solVal >= 0 ? "+" : "")\(formatSOL(solVal))◎")
                            .fontWeight(.semibold)
                            .foregroundStyle(c)
                        if let solPct = position.pnl.percentNative {
                            Text("  \(formatPercent(solPct))")
                                .foregroundStyle(c.opacity(0.8))
                        }
                    }
                }
            }

            // ── Bins bar ────────────────────────────────────────
            if showBins && position.hasRange {
                StrategyBinsView(position: position)
                    .padding(.top, 7)
            } else if showBins && position.isDAMM {
                ValueSplitBar(position: position)
                    .padding(.top, 7)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 8)
                .fill(Color.primary.opacity(0.04))
                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color.primary.opacity(0.08), lineWidth: 1))
        )
    }

    @ViewBuilder
    private var rangeRow: some View {
        let pr = position.priceRange
        if position.isDAMM {
            let current = pr.count >= 3 ? pr[2] : 0
            Row("Price") {
                Text("full range").foregroundStyle(.secondary)
                if current > 0 {
                    Text("  ▸ \(formatPrice(current))").foregroundStyle(.orange)
                }
            }
            if let entry = position.entryPrice, current > 0 {
                let change = (current / entry - 1) * 100
                Row("Entry") {
                    Text(formatPrice(entry)).foregroundStyle(.secondary)
                    Text(" → \(formatPrice(current))").foregroundStyle(.secondary)
                    Text("  \(formatPercent(change))")
                        .fontWeight(.semibold)
                        .foregroundStyle(change >= 0 ? Color.green : lossRed)
                }
            }
        } else if pr.count >= 3, pr.contains(where: { $0 > 0 }) {
            Row("Range") {
                Text("\(formatPrice(pr[0])) – \(formatPrice(pr[1]))")
                    .foregroundStyle(.primary.opacity(0.75))
                Text("  ▸ \(formatPrice(pr[2]))")
                    .fontWeight(.medium)
                    .foregroundStyle(rangeStatus == .inRange ? Color.orange : lossRed)
            }
        }
    }

    private func pair(_ a0: Double, _ s0: String, _ a1: Double, _ s1: String, color: Color) -> some View {
        Text("\(formatToken(a0)) \(s0) + \(formatToken(a1)) \(s1)")
            .foregroundStyle(color)
    }
}

// MARK: - Small row/label helpers

/// One stats line: fixed-width label, single-line monospaced content that shrinks before wrapping.
private struct Row<Content: View>: View {
    let label: String
    @ViewBuilder let content: Content
    init(_ label: String, @ViewBuilder content: () -> Content) {
        self.label = label
        self.content = content()
    }
    var body: some View {
        HStack(spacing: 0) {
            Label_(label)
            HStack(spacing: 0) { content }
                .font(.system(size: 10, design: .monospaced))
                .lineLimit(1)
        }
    }
}

private struct Label_: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text)
            .font(.system(size: 10))
            .foregroundStyle(.secondary)
            .frame(width: 44, alignment: .leading)
    }
}

// MARK: - DAMM value split

/// DAMM v2 has no bins: show how the position's value splits between the two tokens.
/// A constant-product pool keeps this near 50/50, so a skew is worth noticing.
struct ValueSplitBar: View {
    let position: Position

    private let solColor   = Color(red: 0.25, green: 0.78, blue: 1.0)
    private let tokenColor = Color(red: 0.58, green: 0.42, blue: 1.0)

    /// Share of value held in token1 (the quote side, drawn on the left like DLMM).
    private var quoteShare: Double? {
        let price = position.priceRange.count >= 3 ? position.priceRange[2] : 0
        let v0 = position.amount0 * price, v1 = position.amount1
        guard price > 0, v0 + v1 > 0 else { return nil }
        return v1 / (v0 + v1)
    }

    var body: some View {
        if let share = quoteShare {
            VStack(spacing: 3) {
                GeometryReader { proxy in
                    let w = proxy.size.width
                    ZStack(alignment: .leading) {
                        HStack(spacing: 1) {
                            Rectangle().fill(solColor.opacity(0.8)).frame(width: max(w * share - 0.5, 0))
                            Rectangle().fill(tokenColor.opacity(0.8))
                        }
                        Path { p in
                            p.move(to: CGPoint(x: w / 2, y: 0))
                            p.addLine(to: CGPoint(x: w / 2, y: proxy.size.height))
                        }
                        .stroke(Color.white.opacity(0.9), style: StrokeStyle(lineWidth: 1.5, dash: [3, 2]))
                    }
                }
                .frame(height: 10)
                .clipShape(RoundedRectangle(cornerRadius: 3))

                HStack {
                    Text("\(position.tokenName1) \(Int((share * 100).rounded()))%")
                    Spacer()
                    Text("\(position.tokenName0) \(Int(((1 - share) * 100).rounded()))%")
                }
                .font(.system(size: 8.5, design: .monospaced))
                .foregroundStyle(.tertiary)
            }
        }
    }
}

// MARK: - Strategy Bins View

/// Liquidity shape over the position's bin range.
/// The x axis spans the range plus the active bin, so an out-of-range position shows
/// where price is relative to the range instead of losing the marker off the edge.
struct StrategyBinsView: View {
    let position: Position

    private let solColor   = Color(red: 0.25, green: 0.78, blue: 1.0)
    private let tokenColor = Color(red: 0.58, green: 0.42, blue: 1.0)
    private static let maxBars = 56

    private var lower: Int { position.tickLower }
    private var upper: Int { position.tickUpper }
    private var active: Int { position.activeBin }
    /// Number of bins in the range, both ends included.
    private var rangeBins: Int { max(upper - lower + 1, 1) }
    private var barCount: Int { min(rangeBins, Self.maxBars) }

    private var outOfRange: Bool { active < lower || active > upper }

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Canvas { ctx, size in
                let domainLo = Double(min(lower, active))
                let domainHi = Double(max(upper, active) + 1)
                let span = max(domainHi - domainLo, 1)
                func x(_ bin: Double) -> CGFloat { CGFloat((bin - domainLo) / span) * size.width }

                // Shade the gap between price and the range when out of range.
                if outOfRange {
                    let a = x(Double(active < lower ? active : upper + 1))
                    let b = x(Double(active < lower ? lower : active + 1))
                    ctx.fill(Path(CGRect(x: a, y: 0, width: max(b - a, 1), height: size.height)),
                             with: .color(Color.red.opacity(0.10)))
                }

                let heights = computeHeights()
                let n = barCount
                let gap: CGFloat = n > 30 ? 1 : 1.5
                for i in 0..<n {
                    let start = Double(lower) + Double(i) * Double(rangeBins) / Double(n)
                    let end = Double(lower) + Double(i + 1) * Double(rangeBins) / Double(n)
                    let x0 = x(start), x1 = x(end)
                    let barH = size.height * CGFloat(heights[i])
                    let rect = CGRect(x: x0 + gap / 2, y: size.height - barH,
                                      width: max(x1 - x0 - gap, 0.8), height: barH)
                    // DLMM: bins below the active bin hold the quote token, above it the base token.
                    let mid = (start + end) / 2
                    let base = mid <= Double(active) + 0.5 ? solColor : tokenColor
                    ctx.fill(Path(roundedRect: rect, cornerRadius: 0.8),
                             with: .color(base.opacity(outOfRange ? 0.55 : 0.8)))
                }

                // Active-bin marker
                let ax = min(max(x(Double(active) + 0.5), 1), size.width - 1)
                var line = Path()
                line.move(to: CGPoint(x: ax, y: 0))
                line.addLine(to: CGPoint(x: ax, y: size.height))
                ctx.stroke(line,
                           with: .color(outOfRange ? Color.red : Color.white.opacity(0.9)),
                           style: StrokeStyle(lineWidth: 1.5, dash: [3, 2]))
            }
            .frame(height: 26)
            .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 4))

            HStack(spacing: 4) {
                Text(String(lower))
                Spacer()
                Text(activeLabel)
                    .foregroundStyle(outOfRange ? lossRed.opacity(0.9) : .secondary)
                Spacer()
                Text(String(upper))
            }
            .font(.system(size: 8.5, design: .monospaced))
            .foregroundStyle(.tertiary)
            .lineLimit(1)
        }
    }

    private var activeLabel: String {
        if active < lower { return "▸ \(active)  \(lower - active) bins below" }
        if active > upper { return "▸ \(active)  \(active - upper) bins above" }
        return "▸ \(active)"
    }

    // ── Height distribution per strategy ─────────────────────────
    private func computeHeights() -> [Double] {
        let n = barCount
        func bucket(of bin: Int) -> Int {
            min(max((bin - lower) * n / rangeBins, 0), n - 1)
        }

        // Real liquidity, as (firstBin, lastBin, weight) segments:
        // DLMM Pro buckets from LPAgent, or per-bin liquidity from Hawksight or the chain when it covers the range.
        // LPAgent's plain `bins` only hold the lower/upper/active bins, which is not a distribution.
        var segments: [(Int, Int, Double)] = position.buckets.map {
            ($0.bucketTickLower, $0.bucketTickUpper - 1, $0.valueInY)
        }
        if segments.isEmpty {
            let real = position.bins.compactMap { bin -> (Int, Int, Double)? in
                guard bin.binId >= lower, bin.binId <= upper,
                      let liq = bin.positionLiquidity.flatMap(Double.init) else { return nil }
                return (bin.binId, bin.binId, liq)
            }
            if real.count >= max(rangeBins / 2, 3) { segments = real }
        }
        if !segments.isEmpty {
            var sums = [Double](repeating: 0, count: n)
            var counts = [Double](repeating: 0, count: n)
            for (first, last, weight) in segments where last >= lower && first <= upper {
                // A segment can be wider or narrower than a bar: spread it per bin.
                let lo = max(first, lower), hi = min(last, upper)
                let perBin = weight / Double(last - first + 1)
                var bin = lo
                while bin <= hi {
                    let b = bucket(of: bin)
                    // Step to the end of this bar (or segment) in one go.
                    let barEnd = lower + ((b + 1) * rangeBins + n - 1) / n - 1
                    let stepEnd = min(hi, max(barEnd, bin))
                    let width = Double(stepEnd - bin + 1)
                    sums[b] += perBin * width
                    counts[b] += width
                    bin = stepEnd + 1
                }
            }
            let avg = zip(sums, counts).map { $1 > 0 ? $0 / $1 : 0 }
            if let maxV = avg.max(), maxV > 0 {
                return avg.map { max(0.03, $0 / maxV) }
            }
        }

        let activeIdx = Double(bucket(of: active))
        let strat = position.strategyType.lowercased()
        var h = [Double](repeating: 1, count: n)

        if strat.contains("curve") {
            // Bell curve: peak at active bin, tapering toward edges
            let sigma = Double(n) * 0.22
            for i in 0..<n {
                let dx = Double(i) - activeIdx
                h[i] = exp(-0.5 * (dx / sigma) * (dx / sigma))
            }
        } else if strat.contains("bidask") {
            // Single continuous descent left→right; the active line only splits the colors.
            for i in 0..<n {
                h[i] = 1.0 - (Double(i) / Double(max(n - 1, 1))) * 0.9
            }
        }
        // Spot / Manual / unknown: flat.
        let maxH = h.max() ?? 1.0
        return h.map { max(0.03, $0 / maxH) }
    }
}

// MARK: - Bottom Bar

struct BottomBar: View {
    @Environment(PositionStore.self) var store

    var body: some View {
        HStack(spacing: 8) {
            if store.isLoading {
                ProgressView().scaleEffect(0.55)
                Text("Refreshing…")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            } else if let updated = store.lastUpdated {
                Text("Updated \(timeString(updated))")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }

            if let err = store.errorMessage {
                Text(err)
                    .font(.system(size: 11))
                    .foregroundStyle(.red)
                    .lineLimit(1)
            }

            Spacer()

            Button {
                SettingsWindow.shared.open(store: store)
            } label: {
                Image(systemName: "gearshape")
                    .font(.system(size: 12, weight: .medium))
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)

            Button {
                Task { await store.refresh() }
            } label: {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 12, weight: .medium))
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .disabled(store.isLoading)

            Button("Quit") { NSApplication.shared.terminate(nil) }
                .buttonStyle(.plain)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
        }
        .padding(.top, 2)
    }

    private func timeString(_ date: Date) -> String {
        let f = DateFormatter()
        f.timeStyle = .medium
        return f.string(from: date)
    }
}

// MARK: - Settings

final class SettingsWindow: NSObject, NSWindowDelegate {
    static let shared = SettingsWindow()
    private var window: NSPanel?

    @MainActor
    func open(store: PositionStore) {
        hideMenuBarWindow()

        if let window {
            bringToFront(window)
            return
        }

        let panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 680, height: 430),
            styleMask: [.titled, .closable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        panel.title = "RangeBar Settings"
        panel.center()
        panel.isReleasedWhenClosed = false
        panel.isFloatingPanel = true
        panel.level = .floating
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        panel.delegate = self
        panel.contentView = NSHostingView(rootView: SettingsView(onClose: { [weak self, weak panel] in
            panel?.close()
            self?.window = nil
        }).environment(store))

        window = panel
        bringToFront(panel)
    }

    @MainActor
    private func hideMenuBarWindow() {
        for candidate in NSApp.windows {
            if let window, candidate === window { continue }
            candidate.orderOut(nil)
        }
    }

    @MainActor
    private func bringToFront(_ window: NSWindow) {
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        window.orderFrontRegardless()
    }

    func windowWillClose(_ notification: Notification) {
        guard let closing = notification.object as? NSWindow,
              let current = window,
              closing === current else { return }
        window = nil
    }
}

struct SettingsView: View {
    @Environment(PositionStore.self) var store
    var onClose: () -> Void = {}
    @State private var draftWallets: [WalletConfig] = []
    @State private var apiKey = ""
    @State private var settingsError: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("Settings")
                    .font(.title2.bold())
                Spacer()
                Button {
                    draftWallets.append(WalletConfig(name: "", address: "", linkMode: .app))
                } label: {
                    Label("Add Wallet", systemImage: "plus")
                }
            }

            VStack(alignment: .leading, spacing: 8) {
                Text("LPAgent API")
                    .font(.headline)
                SecureField("LPAgent API key", text: $apiKey)
                    .textFieldStyle(.roundedBorder)
            }

            VStack(alignment: .leading, spacing: 8) {
                Text("Wallets")
                    .font(.headline)

                if draftWallets.isEmpty {
                    Text("No wallets yet. Add one to start tracking positions.")
                        .foregroundStyle(.secondary)
                        .padding(.vertical, 12)
                } else {
                    ScrollView {
                        VStack(spacing: 8) {
                            ForEach($draftWallets) { $wallet in
                                WalletSettingsRow(wallet: $wallet) {
                                    draftWallets.removeAll { $0.id == wallet.id }
                                }
                            }
                        }
                        .padding(.trailing, 4)
                    }
                    .frame(maxHeight: 160)
                }
            }

            if let settingsError {
                Text(settingsError)
                    .font(.system(size: 11))
                    .foregroundStyle(.red)
                    .lineLimit(2)
            }

            Spacer()

            HStack {
                Text("Link seçimi pozisyon başlığına tıklayınca hangi Meteora domaininin açılacağını belirler.")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Cancel") { onClose() }
                Button("Save") { save() }
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 680, height: 430)
        .onAppear {
            draftWallets = store.wallets
            apiKey = APIKeyStore.apiKey ?? ""
        }
    }

    private func save() {
        do {
            try APIKeyStore.saveAPIKey(apiKey)
            store.saveWallets(draftWallets)
            onClose()
        } catch {
            settingsError = error.localizedDescription
        }
    }
}

struct WalletSettingsRow: View {
    @Binding var wallet: WalletConfig
    let onDelete: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            TextField("Name", text: $wallet.name)
                .frame(width: 90)
            TextField("Wallet address", text: $wallet.address)
                .textFieldStyle(.roundedBorder)
            Picker("Network", selection: Binding(
                get: { wallet.resolvedNetwork },
                set: { wallet.network = $0 }
            )) {
                ForEach(WalletNetwork.allCases) { network in
                    Text(network.title).tag(network)
                }
            }
            .labelsHidden()
            .frame(width: 85)
            if wallet.resolvedNetwork == .solana {
                Picker("Link", selection: $wallet.linkMode) {
                    ForEach(MeteoraLinkMode.allCases) { mode in
                        Text(mode.title).tag(mode)
                    }
                }
                .labelsHidden()
                .frame(width: 100)
            }
            Button(role: .destructive, action: onDelete) {
                Image(systemName: "trash")
            }
            .buttonStyle(.plain)
        }
    }
}

// MARK: - Formatters

// Amounts show at most one decimal once they reach 1; smaller values keep just enough to not read as 0.
private func formatUSD(_ value: Double) -> String {
    let sign = value < 0 ? "-" : ""
    let m = abs(value)
    if m < 0.005  { return "$0" }
    if m >= 1000  { return sign + String(format: "$%.0f", m) }
    if m >= 1     { return sign + String(format: "$%.1f", m) }
    return sign + String(format: "$%.2f", m)
}

private func formatPercent(_ value: Double) -> String {
    String(format: "%@%.1f%%", value >= 0 ? "+" : "", value)
}

private func formatCompactUSD(_ value: Double) -> String {
    let magnitude = abs(value)
    if magnitude >= 1_000_000_000 { return String(format: "$%.1fB", value / 1_000_000_000) }
    if magnitude >= 1_000_000 { return String(format: "$%.1fM", value / 1_000_000) }
    if magnitude >= 1_000 { return String(format: "$%.1fK", value / 1_000) }
    return formatUSD(value)
}

private func formatSOL(_ value: Double) -> String {
    let m = abs(value)
    if m >= 1    { return String(format: "%.1f", value) }
    if m >= 0.01 { return String(format: "%.2f", value) }
    if m == 0    { return "0" }
    return String(format: "%.3f", value)
}

private func formatToken(_ amount: Double) -> String {
    if amount == 0         { return "0" }
    if amount >= 1_000_000 { return String(format: "%.1fM", amount / 1_000_000) }
    if amount >= 1_000     { return String(format: "%.1fK", amount / 1_000) }
    if amount >= 1         { return String(format: "%.1f", amount) }
    if amount >= 0.01      { return String(format: "%.2f", amount) }
    if amount >= 0.0001    { return String(format: "%.4f", amount) }
    return formatPrice(amount)
}

/// Prices below 0.001 use subscript-zero notation: 0.00003358 → "0.0₄3358".
func formatPrice(_ p: Double) -> String {
    if p <= 0     { return "0" }
    if p >= 100   { return String(format: "%.0f", p) }
    if p >= 1     { return String(format: "%.2f", p) }
    if p >= 0.001 { return String(format: "%.4f", p) }
    var zeros = Int(floor(-log10(p)))          // zeros right after "0."
    var digits = Int((p * pow(10, Double(zeros + 4))).rounded())
    if digits >= 10000 { digits /= 10; zeros -= 1 }
    let subscripts = Array("₀₁₂₃₄₅₆₇₈₉")
    let sub = String(String(zeros).compactMap { $0.wholeNumberValue.map { subscripts[$0] } })
    return "0.0\(sub)\(digits)"
}

#Preview {
    ContentView()
        .environment(PositionStore())
}
