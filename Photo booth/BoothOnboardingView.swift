

import SwiftUI
import Combine
// ─────────────────────────────────────────────────────────────────
// MARK: - Entry Point
// ─────────────────────────────────────────────────────────────────
struct BoothOnboardingView: View {
    var onComplete: () -> Void = {}

    @State private var page = 0
    @State private var curtainOpen = false   // booth curtain state
    @State private var bulbFlicker = false   // ambient light flicker

    let totalPages = 5

    var body: some View {
        ZStack {
            // ── Booth interior background
            BoothInteriorBG(bulbFlicker: bulbFlicker)
                .ignoresSafeArea()

            // ── Curtain (slides in from sides on page change)
            CurtainLayer(isOpen: curtainOpen)
                .ignoresSafeArea()
                .zIndex(10)
                .allowsHitTesting(false)

            // ── Page content
            Group {
                switch page {
                case 0: WelcomePage()
                case 1: HowItWorksPage()
                case 2: FiltersPage()
                case 3: StripPage()
                case 4: CountdownFlashPage(onReady: advancePage)
                default: EmptyView()
                }
            }
            .transition(.opacity)
            .animation(.easeInOut(duration: 0.3), value: page)
            .zIndex(5)

            // ── Navigation controls (hidden on page 4 — it auto-advances)
            if page < 4 {
                VStack {
                    Spacer()
                    OnboardingNav(page: $page, total: totalPages,
                                  onNext: advancePage, onSkip: finish)
                        .padding(.bottom, 44)
                }
                .zIndex(6)
            }
        }
        .onAppear { startBulbEffect() }
        .preferredColorScheme(.dark)
    }

    func advancePage() {
        guard page < totalPages - 1 else { finish(); return }
        // Curtain close → swap page → curtain open
        withAnimation(.easeIn(duration: 0.28)) { curtainOpen = false }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.32) {
            page += 1
            withAnimation(.easeOut(duration: 0.38)) { curtainOpen = true }
        }
    }

    func finish() {
        UserDefaults.standard.set(true, forKey: "booth_onboarding_done")
        onComplete()
    }

    func startBulbEffect() {
        curtainOpen = true  // open on first appear
        // Subtle bulb flicker every few seconds
        func schedule() {
            let delay = Double.random(in: 3.0...7.0)
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
                withAnimation(.easeInOut(duration: 0.06)) { bulbFlicker = true }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.06) {
                    withAnimation(.easeInOut(duration: 0.06)) { bulbFlicker = false }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                        withAnimation(.easeInOut(duration: 0.06)) { bulbFlicker = true }
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.06) {
                            withAnimation { bulbFlicker = false }
                            schedule()
                        }
                    }
                }
            }
        }
        schedule()
    }
}

// ─────────────────────────────────────────────────────────────────
// MARK: - Booth Interior Background
// ─────────────────────────────────────────────────────────────────
struct BoothInteriorBG: View {
    let bulbFlicker: Bool

    var body: some View {
        ZStack {
            // Base — very dark burgundy wood
            Color(hex: "0E0608")

            // Wood grain texture lines
            VStack(spacing: 0) {
                ForEach(0..<60, id: \.self) { i in
                    Rectangle()
                        .fill(Color(hex: "1A0C0E").opacity(i % 3 == 0 ? 0.9 : 0.4))
                        .frame(height: i % 7 == 0 ? 3 : 1)
                }
            }
            .opacity(0.6)

            // Overhead bulb warm glow — center top
            RadialGradient(
                colors: [
                    Color(hex: "FFD97A").opacity(bulbFlicker ? 0.08 : 0.22),
                    Color(hex: "C9783A").opacity(bulbFlicker ? 0.04 : 0.12),
                    .clear
                ],
                center: UnitPoint(x: 0.5, y: -0.1),
                startRadius: 20,
                endRadius: 400
            )

            // Side vignette — booth walls
            HStack(spacing: 0) {
                LinearGradient(
                    colors: [Color.black.opacity(0.7), .clear],
                    startPoint: .leading, endPoint: .trailing
                ).frame(width: 80)
                Spacer()
                LinearGradient(
                    colors: [.clear, Color.black.opacity(0.7)],
                    startPoint: .leading, endPoint: .trailing
                ).frame(width: 80)
            }

            // Bottom vignette
            VStack {
                Spacer()
                LinearGradient(
                    colors: [.clear, Color.black.opacity(0.6)],
                    startPoint: .top, endPoint: .bottom
                ).frame(height: 160)
            }

            // Bulb fixture at top
            VStack {
                BulbFixture(isFlickering: bulbFlicker)
                    .padding(.top, 52)
                Spacer()
            }
        }
    }
}

struct BulbFixture: View {
    let isFlickering: Bool
    var body: some View {
        VStack(spacing: 0) {
            // Wire
            Rectangle()
                .fill(Color(hex: "3A2020"))
                .frame(width: 2, height: 20)
            // Socket
            RoundedRectangle(cornerRadius: 3)
                .fill(Color(hex: "2A1818"))
                .frame(width: 14, height: 8)
            // Bulb
            ZStack {
                // Glow halo
                Circle()
                    .fill(Color(hex: "FFD97A").opacity(isFlickering ? 0.1 : 0.5))
                    .frame(width: 50, height: 50)
                    .blur(radius: 12)
                // Glass
                Ellipse()
                    .fill(
                        RadialGradient(
                            colors: [
                                Color(hex: "FFF5C0").opacity(isFlickering ? 0.4 : 1.0),
                                Color(hex: "FFD060").opacity(isFlickering ? 0.2 : 0.7)
                            ],
                            center: .center,
                            startRadius: 2,
                            endRadius: 12
                        )
                    )
                    .frame(width: 22, height: 26)
                // Filament
                Path { p in
                    p.move(to: CGPoint(x: 11, y: 20))
                    p.addCurve(to: CGPoint(x: 11, y: 8),
                               control1: CGPoint(x: 6, y: 16),
                               control2: CGPoint(x: 16, y: 12))
                }
                .stroke(Color(hex: "FFB020").opacity(isFlickering ? 0.3 : 0.8), lineWidth: 0.8)
                .frame(width: 22, height: 26)
            }
        }
    }
}

// ─────────────────────────────────────────────────────────────────
// MARK: - Curtain Layer
// ─────────────────────────────────────────────────────────────────
struct CurtainLayer: View {
    let isOpen: Bool

    var body: some View {
        GeometryReader { geo in
            HStack(spacing: 0) {
                // Left curtain panel
                CurtainPanel(fromLeft: true, isOpen: isOpen, screenW: geo.size.width)
                // Right curtain panel
                CurtainPanel(fromLeft: false, isOpen: isOpen, screenW: geo.size.width)
            }
        }
    }
}

struct CurtainPanel: View {
    let fromLeft: Bool
    let isOpen: Bool
    let screenW: CGFloat

    var offset: CGFloat {
        let half = screenW / 2
        if isOpen {
            return fromLeft ? -half : half
        } else {
            return 0
        }
    }

    var body: some View {
        ZStack {
            // Main curtain fabric
            Rectangle()
                .fill(
                    LinearGradient(
                        colors: [
                            Color(hex: fromLeft ? "8B1A1A" : "7A1515"),
                            Color(hex: fromLeft ? "6B1010" : "5C0C0C"),
                            Color(hex: fromLeft ? "8B1A1A" : "7A1515"),
                            Color(hex: fromLeft ? "5C0C0C" : "4A0808"),
                        ],
                        startPoint: fromLeft ? .leading : .trailing,
                        endPoint: fromLeft ? .trailing : .leading
                    )
                )

            // Vertical fold lines (velvet fabric effect)
            HStack(spacing: 0) {
                ForEach(0..<8, id: \.self) { i in
                    Rectangle()
                        .fill(
                            LinearGradient(
                                colors: [
                                    Color.black.opacity(i % 2 == 0 ? 0.25 : 0.0),
                                    Color.white.opacity(i % 2 == 0 ? 0.04 : 0.08),
                                    Color.black.opacity(i % 2 == 0 ? 0.15 : 0.0),
                                ],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                }
            }

            // Inner edge shadow
            HStack {
                if fromLeft { Spacer() }
                LinearGradient(
                    colors: [
                        Color.black.opacity(0.5),
                        Color.black.opacity(0.0)
                    ],
                    startPoint: fromLeft ? .trailing : .leading,
                    endPoint: fromLeft ? .leading : .trailing
                )
                .frame(width: 32)
                if !fromLeft { Spacer() }
            }

            // Curtain top gather/ruffle
            VStack {
                CurtainRuffle()
                    .frame(height: 28)
                Spacer()
            }
        }
        .frame(maxWidth: .infinity)
        .offset(x: offset)
        .animation(.spring(response: 0.55, dampingFraction: 0.78), value: isOpen)
    }
}

struct CurtainRuffle: View {
    var body: some View {
        GeometryReader { geo in
            Canvas { ctx, size in
                let folds = 12
                let w = size.width / CGFloat(folds)
                for i in 0..<folds {
                    let x = CGFloat(i) * w
                    var p = Path()
                    p.move(to: CGPoint(x: x, y: 0))
                    p.addCurve(
                        to: CGPoint(x: x + w, y: 0),
                        control1: CGPoint(x: x + w * 0.25, y: 28),
                        control2: CGPoint(x: x + w * 0.75, y: 28)
                    )
                    p.addLine(to: CGPoint(x: x + w, y: 4))
                    p.addCurve(
                        to: CGPoint(x: x, y: 4),
                        control1: CGPoint(x: x + w * 0.75, y: 32),
                        control2: CGPoint(x: x + w * 0.25, y: 32)
                    )
                    p.closeSubpath()
                    ctx.fill(p, with: .color(Color(hex: "6B1010").opacity(0.9)))
                    ctx.stroke(p, with: .color(Color(hex: "9B2A2A").opacity(0.4)), lineWidth: 0.5)
                }
            }
        }
    }
}

// ─────────────────────────────────────────────────────────────────
// MARK: - Page 1: Welcome — "Step Inside"
// ─────────────────────────────────────────────────────────────────
struct WelcomePage: View {
    @State private var signGlow = false
    @State private var arrowBounce = false

    var body: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 80)

            // Neon / illuminated sign
            VStack(spacing: 16) {
                NeonSign(text: "PHOTO", size: 52)
                NeonSign(text: "BOOTH", size: 52)
                    .offset(x: 6)
            }
            .opacity(signGlow ? 1 : 0.6)
            .animation(.easeInOut(duration: 1.8).repeatForever(autoreverses: true), value: signGlow)

            Spacer(minLength: 36)

            // Chalk instruction panel
            ChalkPanel {
                VStack(spacing: 10) {
                    ChalkText("Welcome.", size: 28, style: .display)
                    ChalkText("You've just stepped inside\nthe most fun 2 square feet\non the internet.", size: 15, style: .body)
                }
            }
            .padding(.horizontal, 32)

            Spacer(minLength: 28)

            // Animated "step in" arrow
            VStack(spacing: 6) {
                ForEach(0..<3, id: \.self) { i in
                    Image(systemName: "chevron.down")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(Color(hex: "C9A84C").opacity(0.6 - Double(i) * 0.15))
                        .offset(y: arrowBounce ? 4 : 0)
                        .animation(
                            .easeInOut(duration: 0.7)
                            .repeatForever(autoreverses: true)
                            .delay(Double(i) * 0.12),
                            value: arrowBounce
                        )
                }
            }

            Spacer(minLength: 100)
        }
        .onAppear { signGlow = true; arrowBounce = true }
    }
}

// ─────────────────────────────────────────────────────────────────
// MARK: - Page 2: How It Works — "The Instructions Card"
// ─────────────────────────────────────────────────────────────────
struct HowItWorksPage: View {
    @State private var visibleSteps: Set<Int> = []

    let steps: [(icon: String, title: String, desc: String)] = [
        ("camera.viewfinder",  "Strike a Pose",    "Aim the camera. Fix your hair. Or don't."),
        ("3.circle.fill",      "3… 2… 1…",         "Watch the countdown. Get ready. Look alive."),
        ("bolt.fill",          "FLASH",             "The magic happens. Multiple shots, one session."),
        ("film",               "Your Strip Appears","Four moments printed on one glorious strip."),
    ]

    var body: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 80)

            ChalkPanel {
                VStack(alignment: .leading, spacing: 6) {
                    ChalkText("HOW IT WORKS", size: 13, style: .label)
                    ChalkText("Four shots.\nOne strip.\nPure joy.", size: 26, style: .display)
                }
            }
            .padding(.horizontal, 28)

            Spacer(minLength: 24)

            // Step cards — appear one by one
            VStack(spacing: 10) {
                ForEach(steps.indices, id: \.self) { i in
                    InstructionCard(
                        step: i + 1,
                        icon: steps[i].icon,
                        title: steps[i].title,
                        desc: steps[i].desc
                    )
                    .opacity(visibleSteps.contains(i) ? 1 : 0)
                    .offset(x: visibleSteps.contains(i) ? 0 : -30)
                    .animation(.spring(response: 0.5, dampingFraction: 0.78).delay(Double(i) * 0.14), value: visibleSteps)
                }
            }
            .padding(.horizontal, 28)

            Spacer(minLength: 100)
        }
        .onAppear {
            for i in steps.indices {
                DispatchQueue.main.asyncAfter(deadline: .now() + Double(i) * 0.18) {
                    visibleSteps.insert(i)
                }
            }
        }
    }
}

struct InstructionCard: View {
    let step: Int
    let icon: String
    let title: String
    let desc: String

    var body: some View {
        HStack(spacing: 14) {
            // Step number + icon
            ZStack {
                RoundedRectangle(cornerRadius: 10)
                    .fill(Color(hex: "C0392B").opacity(0.85))
                    .frame(width: 48, height: 48)
                VStack(spacing: 2) {
                    Image(systemName: icon)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundColor(.white)
                    Text("\(step)")
                        .font(.system(size: 8, weight: .black))
                        .foregroundColor(.white.opacity(0.6))
                        .tracking(1)
                }
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.custom("Georgia-Bold", size: 15))
                    .foregroundColor(Color(hex: "FAF0D8"))
                Text(desc)
                    .font(.system(size: 12, weight: .regular))
                    .foregroundColor(Color(hex: "C8A87A").opacity(0.8))
            }
            Spacer()
        }
        .padding(12)
        .background(Color(hex: "1A0C0E").opacity(0.85))
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color(hex: "4A2020").opacity(0.6), lineWidth: 1))
    }
}

// ─────────────────────────────────────────────────────────────────
// MARK: - Page 3: Filters — "The Mood Board"
// ─────────────────────────────────────────────────────────────────
struct FiltersPage: View {
    @State private var spinningFilter = 0
    @State private var filterTimer: Timer?

    let filterData: [(name: String, hex: String, desc: String)] = [
        ("Natural",  "FAF0D8", "True to life"),
        ("Chrome",   "B8C8D8", "Cool & crisp"),
        ("Noir",     "484848", "Timeless black & white"),
        ("Sepia",    "C89050", "Golden nostalgia"),
        ("Vivid",    "E8365D", "Colours that pop"),
        ("Fade",     "A8B8C0", "Dreamy & soft"),
        ("Warm",     "D4783A", "Sunlit glow"),
    ]

    var body: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 80)

            ChalkPanel {
                VStack(spacing: 6) {
                    ChalkText("FILTERS", size: 13, style: .label)
                    ChalkText("Seven moods.\nPick yours.", size: 26, style: .display)
                }
            }
            .padding(.horizontal, 28)

            Spacer(minLength: 28)

            // Rotating filter preview — like a spinning wheel
            ZStack {
                // Background disc
                Circle()
                    .fill(Color(hex: "120608"))
                    .frame(width: 240, height: 240)
                    .overlay(Circle().stroke(Color(hex: "3A1818").opacity(0.8), lineWidth: 1))

                // Filter swatches arranged in a circle
                ForEach(filterData.indices, id: \.self) { i in
                    let angle = Double(i) * (360.0 / Double(filterData.count)) - 90
                    let isActive = i == spinningFilter
                    FilterSwatch(
                        name: filterData[i].name,
                        hex: filterData[i].hex,
                        isActive: isActive
                    )
                    .offset(
                        x: cos(angle * .pi / 180) * 88,
                        y: sin(angle * .pi / 180) * 88
                    )
                    .scaleEffect(isActive ? 1.25 : 1.0)
                    .animation(.spring(response: 0.4, dampingFraction: 0.7), value: spinningFilter)
                }

                // Center display
                VStack(spacing: 4) {
                    Text(filterData[spinningFilter].name)
                        .font(.custom("Georgia-Bold", size: 16))
                        .foregroundColor(Color(hex: filterData[spinningFilter].hex))
                    Text(filterData[spinningFilter].desc)
                        .font(.system(size: 10, weight: .medium))
                        .foregroundColor(Color(hex: "C8A87A").opacity(0.7))
                        .tracking(0.5)
                }
                .animation(.easeInOut(duration: 0.2), value: spinningFilter)
            }

            Spacer(minLength: 20)

            ChalkText("Tap any filter in the app\nbefore you shoot.", size: 13, style: .caption)
                .padding(.horizontal, 40)

            Spacer(minLength: 100)
        }
        .onAppear {
            filterTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { _ in
                spinningFilter = (spinningFilter + 1) % filterData.count
            }
        }
        .onDisappear { filterTimer?.invalidate() }
    }
}

struct FilterSwatch: View {
    let name: String
    let hex: String
    let isActive: Bool

    var body: some View {
        ZStack {
            Circle()
                .fill(Color(hex: hex).opacity(isActive ? 1.0 : 0.6))
                .frame(width: isActive ? 36 : 28, height: isActive ? 36 : 28)
                .shadow(color: Color(hex: hex).opacity(isActive ? 0.5 : 0), radius: 8)
            if isActive {
                Circle()
                    .stroke(Color.white.opacity(0.7), lineWidth: 1.5)
                    .frame(width: 36, height: 36)
            }
        }
    }
}

// ─────────────────────────────────────────────────────────────────
// MARK: - Page 4: Strip — "The Reveal"
// ─────────────────────────────────────────────────────────────────
struct StripPage: View {
    @State private var stripProgress: CGFloat = 0   // 0→1 strip "prints" out
    @State private var photosVisible = 0            // how many frames revealed

    var body: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 70)

            ChalkPanel {
                VStack(spacing: 6) {
                    ChalkText("THE STRIP", size: 13, style: .label)
                    ChalkText("Your memories,\nprinted in seconds.", size: 26, style: .display)
                }
            }
            .padding(.horizontal, 28)

            Spacer(minLength: 28)

            // Animated strip printing out of a slot
            ZStack(alignment: .top) {
                // Printer slot
                PrinterSlot()

                // The strip emerging
                VStack(spacing: 0) {
                    // Top gap (slot area)
                    Color.clear.frame(height: 28)

                    // Strip itself
                    AnimatedStrip(photosVisible: photosVisible)
                        .frame(width: 160)
                        .offset(y: -stripProgress * 20)
                }
                .mask(
                    VStack(spacing: 0) {
                        Color.clear.frame(height: 28)
                        LinearGradient(
                            colors: [.clear, .black],
                            startPoint: .top, endPoint: .bottom
                        ).frame(height: 20)
                        Color.black
                    }
                )
            }
            .frame(height: 360)

            Spacer(minLength: 20)

            ChalkText("Save or share your strip\nright from the app.", size: 13, style: .caption)
                .padding(.horizontal, 40)

            Spacer(minLength: 100)
        }
        .onAppear {
            withAnimation(.spring(response: 1.2, dampingFraction: 0.8).delay(0.3)) {
                stripProgress = 1.0
            }
            // Reveal photos one by one
            for i in 1...4 {
                DispatchQueue.main.asyncAfter(deadline: .now() + Double(i) * 0.45 + 0.4) {
                    withAnimation(.spring(response: 0.4, dampingFraction: 0.75)) {
                        photosVisible = i
                    }
                }
            }
        }
    }
}

struct PrinterSlot: View {
    var body: some View {
        VStack {
            ZStack {
                RoundedRectangle(cornerRadius: 6)
                    .fill(Color(hex: "1A0C0E"))
                    .frame(height: 28)
                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color(hex: "3A1818"), lineWidth: 1))
                // Slot opening
                RoundedRectangle(cornerRadius: 2)
                    .fill(Color.black)
                    .frame(width: 170, height: 8)
                // Roller ridges
                HStack(spacing: 4) {
                    ForEach(0..<20, id: \.self) { _ in
                        Rectangle()
                            .fill(Color(hex: "2A1010"))
                            .frame(width: 2, height: 6)
                    }
                }
            }
            Spacer()
        }
    }
}

struct AnimatedStrip: View {
    let photosVisible: Int
    let frameColors: [String] = ["3A2830", "2A3038", "383028", "302838"]

    var body: some View {
        VStack(spacing: 0) {
            // Strip header
            ZStack {
                Color(hex: "C0392B")
                HStack {
                    ForEach(0..<3, id: \.self) { _ in perfHole }
                    Spacer()
                    Text("PHOTO BOOTH")
                        .font(.custom("Georgia-Bold", size: 8))
                        .tracking(2)
                        .foregroundColor(.white)
                    Spacer()
                    ForEach(0..<3, id: \.self) { _ in perfHole }
                }
                .padding(.horizontal, 8)
            }
            .frame(height: 22)

            // Four photo frames
            VStack(spacing: 6) {
                ForEach(0..<4, id: \.self) { i in
                    ZStack {
                        // Photo placeholder
                        Rectangle()
                            .fill(Color(hex: frameColors[i]))
                            .frame(height: 72)

                        if i < photosVisible {
                            // Revealed — show a pattern simulating a photo
                            PhotoPlaceholderContent(index: i)
                                .transition(.opacity.combined(with: .scale(scale: 0.95)))
                        } else {
                            // Not yet printed
                            Color(hex: "0A0608").opacity(0.8).frame(height: 72)
                        }
                    }
                    .clipShape(Rectangle())
                    .padding(.horizontal, 8)
                }
            }
            .padding(.vertical, 8)

            // Strip footer
            ZStack {
                Color(hex: "C0392B")
                HStack {
                    ForEach(0..<3, id: \.self) { _ in perfHole }
                    Spacer()
                    Text("SAVE  ·  SHARE  ·  REMEMBER")
                        .font(.system(size: 5, weight: .bold))
                        .tracking(1.5)
                        .foregroundColor(.white.opacity(0.8))
                    Spacer()
                    ForEach(0..<3, id: \.self) { _ in perfHole }
                }
                .padding(.horizontal, 8)
            }
            .frame(height: 22)
        }
        .background(Color(hex: "FAF0D8"))
        .clipShape(RoundedRectangle(cornerRadius: 4))
        .shadow(color: .black.opacity(0.5), radius: 20, x: 0, y: 10)
    }

    var perfHole: some View {
        RoundedRectangle(cornerRadius: 1)
            .fill(Color(hex: "96281B"))
            .frame(width: 8, height: 5)
    }
}

struct PhotoPlaceholderContent: View {
    let index: Int
    // Each "photo" has a different gradient feel
    let combos: [(Color, Color)] = [
        (Color(hex: "4A3850"), Color(hex: "2A2040")),
        (Color(hex: "3A4850"), Color(hex: "204038")),
        (Color(hex: "504038"), Color(hex: "403020")),
        (Color(hex: "403850"), Color(hex: "282040")),
    ]

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [combos[index].0, combos[index].1],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            // Silhouette suggestion
            VStack {
                Spacer()
                Ellipse()
                    .fill(Color.black.opacity(0.3))
                    .frame(width: 40, height: 16)
                    .blur(radius: 4)
            }
            .padding(.bottom, 4)

            Circle()
                .fill(Color.white.opacity(0.12))
                .frame(width: 28, height: 28)
                .offset(y: -8)

            // Sparkle — flash artifact
            Image(systemName: "sparkle")
                .font(.system(size: 10))
                .foregroundColor(.white.opacity(0.3))
                .offset(x: 18, y: -20)
        }
    }
}

// ─────────────────────────────────────────────────────────────────
// MARK: - Page 5: Countdown Flash — "Your Rehearsal"
// ─────────────────────────────────────────────────────────────────
struct CountdownFlashPage: View {
    var onReady: () -> Void

    @State private var phase: CountdownPhase = .intro
    @State private var countNumber = 3
    @State private var flashOpacity: Double = 0
    @State private var photosTaken = 0

    enum CountdownPhase {
        case intro, counting, flash, done
    }

    var body: some View {
        ZStack {
            // Flash overlay
            Color.white
                .opacity(flashOpacity)
                .ignoresSafeArea()
                .allowsHitTesting(false)
                .zIndex(20)

            VStack(spacing: 0) {
                Spacer(minLength: 70)

                // Title
                ChalkPanel {
                    VStack(spacing: 6) {
                        ChalkText("READY?", size: 13, style: .label)
                        ChalkText("Let's do a\nrehearsal.", size: 26, style: .display)
                    }
                }
                .padding(.horizontal, 28)
                .opacity(phase == .intro ? 1 : 0)
                .animation(.easeOut(duration: 0.3), value: phase)

                Spacer(minLength: 24)

                // Big countdown number / flash result
                ZStack {
                    if phase == .counting {
                        // Big theatrical countdown
                        CountdownCircle(number: countNumber)
                            .transition(.scale(scale: 0.5).combined(with: .opacity))
                    } else if phase == .flash {
                        // Photo taken indicator
                        PhotoTakenBurst(count: photosTaken)
                            .transition(.scale(scale: 0.8).combined(with: .opacity))
                    } else if phase == .done {
                        // All done — invite to start
                        DoneState(onStart: onReady)
                            .transition(.scale(scale: 0.9).combined(with: .opacity))
                    } else {
                        // Intro — camera viewfinder
                        ViewfinderPreview()
                    }
                }
                .frame(height: 260)
                .animation(.spring(response: 0.4, dampingFraction: 0.75), value: phase)

                Spacer(minLength: 24)

                // Start rehearsal button (only shown in intro)
                if phase == .intro {
                    Button {
                        startRehearsal()
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: "camera.fill")
                                .font(.system(size: 16, weight: .semibold))
                            Text("Start Rehearsal")
                                .font(.custom("Georgia-Bold", size: 17))
                        }
                        .foregroundColor(Color(hex: "1A0608"))
                        .padding(.horizontal, 36)
                        .padding(.vertical, 18)
                        .background(Color(hex: "C9A84C"))
                        .clipShape(Capsule())
                        .shadow(color: Color(hex: "C9A84C").opacity(0.4), radius: 14, x: 0, y: 6)
                    }
                    .transition(.opacity.combined(with: .move(edge: .bottom)))
                }

                Spacer(minLength: 100)
            }
        }
    }

    func startRehearsal() {
        // Haptic
        let g = UIImpactFeedbackGenerator(style: .heavy); g.prepare(); g.impactOccurred()

        // 3 - 2 - 1 - FLASH sequence, simulated
        phase = .counting
        countNumber = 3

        func tick(_ n: Int) {
            countNumber = n
            let g = UIImpactFeedbackGenerator(style: n == 1 ? .heavy : .medium)
            g.prepare(); g.impactOccurred()
            if n > 1 {
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { tick(n - 1) }
            } else {
                // Flash!
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) {
                    doFlash(shotNumber: 1)
                }
            }
        }
        tick(3)
    }

    func doFlash(shotNumber: Int) {
        // Flash animation
        withAnimation(.easeOut(duration: 0.04)) { flashOpacity = 1 }
        withAnimation(.easeIn(duration: 0.4).delay(0.04)) { flashOpacity = 0 }

        let g = UINotificationFeedbackGenerator(); g.prepare(); g.notificationOccurred(.success)

        photosTaken = shotNumber
        phase = .flash

        if shotNumber < 2 {
            // Another shot
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
                phase = .counting
                countNumber = 3
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                    let g2 = UIImpactFeedbackGenerator(style: .heavy)
                    g2.prepare(); g2.impactOccurred()
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) {
                        doFlash(shotNumber: shotNumber + 1)
                    }
                }
            }
        } else {
            // Done!
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
                withAnimation(.spring(response: 0.5, dampingFraction: 0.78)) {
                    phase = .done
                }
            }
        }
    }
}

struct CountdownCircle: View {
    let number: Int
    @State private var scale: CGFloat = 0.5
    @State private var opacity: Double = 0

    var body: some View {
        ZStack {
            // Outer pulse ring
            Circle()
                .stroke(Color(hex: "C0392B").opacity(0.3), lineWidth: 2)
                .frame(width: 180, height: 180)
                .scaleEffect(scale * 1.3)
                .opacity(1 - scale)

            Circle()
                .fill(Color(hex: "C0392B").opacity(0.9))
                .frame(width: 160, height: 160)
                .shadow(color: Color(hex: "C0392B").opacity(0.5), radius: 30)

            Text("\(number)")
                .font(.custom("Georgia-Bold", size: 96))
                .foregroundColor(.white)
                .monospacedDigit()
        }
        .opacity(opacity)
        .scaleEffect(scale)
        .onAppear {
            scale = 0.5; opacity = 0
            withAnimation(.spring(response: 0.3, dampingFraction: 0.6)) {
                scale = 1.0; opacity = 1
            }
            // Shrink out just before 1 second
            withAnimation(.easeIn(duration: 0.18).delay(0.72)) {
                scale = 1.15; opacity = 0
            }
        }
        .id(number)
    }
}

struct PhotoTakenBurst: View {
    let count: Int
    @State private var appeared = false

    var body: some View {
        VStack(spacing: 12) {
            ZStack {
                Circle()
                    .fill(Color(hex: "C9A84C").opacity(0.15))
                    .frame(width: 120, height: 120)
                    .scaleEffect(appeared ? 1.0 : 0.5)

                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 64, weight: .thin))
                    .foregroundColor(Color(hex: "C9A84C"))
                    .scaleEffect(appeared ? 1.0 : 0.3)
            }

            Text("Shot \(count) done!")
                .font(.custom("Georgia-Bold", size: 20))
                .foregroundColor(Color(hex: "FAF0D8"))
                .opacity(appeared ? 1 : 0)
        }
        .onAppear {
            withAnimation(.spring(response: 0.4, dampingFraction: 0.65)) {
                appeared = true
            }
        }
    }
}

struct ViewfinderPreview: View {
    @State private var pulse = false

    var body: some View {
        ZStack {
            // Viewfinder frame
            RoundedRectangle(cornerRadius: 16)
                .stroke(Color(hex: "C9A84C").opacity(0.5), lineWidth: 1.5)
                .frame(width: 200, height: 200)

            // Corner marks
            ForEach(0..<4, id: \.self) { i in
                let flipH = i % 2 == 1
                let flipV = i >= 2
                ViewfinderCornerMark(flipH: flipH, flipV: flipV)
                    .offset(
                        x: flipH ? 72 : -72,
                        y: flipV ? 72 : -72
                    )
            }

            // Center dot
            Circle()
                .fill(Color(hex: "C9A84C"))
                .frame(width: 6, height: 6)

            // Crosshair
            Rectangle().fill(Color(hex: "C9A84C").opacity(0.4)).frame(width: 1, height: 40)
            Rectangle().fill(Color(hex: "C9A84C").opacity(0.4)).frame(width: 40, height: 1)

            // Pulse ring
            Circle()
                .stroke(Color(hex: "C9A84C").opacity(0.3), lineWidth: 1)
                .frame(width: pulse ? 160 : 60, height: pulse ? 160 : 60)
                .opacity(pulse ? 0 : 0.6)
                .animation(.easeOut(duration: 1.6).repeatForever(autoreverses: false), value: pulse)

            // REC indicator
            VStack {
                HStack {
                    Spacer()
                    HStack(spacing: 4) {
                        Circle().fill(Color(hex: "C0392B")).frame(width: 6, height: 6)
                        Text("READY")
                            .font(.system(size: 8, weight: .bold))
                            .tracking(2)
                            .foregroundColor(Color(hex: "C9A84C"))
                    }
                    .padding(.horizontal, 8).padding(.vertical, 4)
                    .background(Color.black.opacity(0.5))
                    .clipShape(Capsule())
                    .padding(12)
                }
                Spacer()
            }
            .frame(width: 200, height: 200)
        }
        .onAppear { pulse = true }
    }
}

struct ViewfinderCornerMark: View {
    let flipH: Bool
    let flipV: Bool
    let len: CGFloat = 18
    let thick: CGFloat = 2

    var body: some View {
        ZStack {
            // Horizontal arm
            Rectangle()
                .fill(Color(hex: "C9A84C"))
                .frame(width: len, height: thick)
                .offset(x: flipH ? -len/2 : len/2)
            // Vertical arm
            Rectangle()
                .fill(Color(hex: "C9A84C"))
                .frame(width: thick, height: len)
                .offset(y: flipV ? -len/2 : len/2)
        }
    }
}

struct DoneState: View {
    var onStart: () -> Void
    @State private var appeared = false

    var body: some View {
        VStack(spacing: 24) {
            // Mini strip preview
            HStack(spacing: 6) {
                ForEach(0..<2, id: \.self) { i in
                    RoundedRectangle(cornerRadius: 4)
                        .fill(
                            LinearGradient(
                                colors: [Color(hex: i == 0 ? "3A2830" : "2A3838"),
                                         Color(hex: i == 0 ? "2A2040" : "183028")],
                                startPoint: .topLeading, endPoint: .bottomTrailing
                            )
                        )
                        .frame(width: 54, height: 72)
                        .overlay(
                            Circle().fill(Color.white.opacity(0.15)).frame(width: 24, height: 24).offset(y: -6)
                        )
                        .clipShape(RoundedRectangle(cornerRadius: 4))
                }
            }
            .scaleEffect(appeared ? 1.0 : 0.8)
            .opacity(appeared ? 1 : 0)

            Text("You're ready!")
                .font(.custom("Georgia-Bold", size: 24))
                .foregroundColor(Color(hex: "FAF0D8"))
                .opacity(appeared ? 1 : 0)

            Button(action: onStart) {
                HStack(spacing: 10) {
                    Image(systemName: "camera.fill")
                        .font(.system(size: 16, weight: .semibold))
                    Text("Open Photo Booth")
                        .font(.custom("Georgia-Bold", size: 17))
                }
                .foregroundColor(Color(hex: "1A0608"))
                .padding(.horizontal, 32)
                .padding(.vertical, 16)
                .background(Color(hex: "C9A84C"))
                .clipShape(Capsule())
                .shadow(color: Color(hex: "C9A84C").opacity(0.4), radius: 14, x: 0, y: 6)
            }
            .opacity(appeared ? 1 : 0)
        }
        .onAppear {
            withAnimation(.spring(response: 0.55, dampingFraction: 0.78).delay(0.1)) {
                appeared = true
            }
        }
    }
}

// ─────────────────────────────────────────────────────────────────
// MARK: - Shared UI Components
// ─────────────────────────────────────────────────────────────────

// Neon sign text
struct NeonSign: View {
    let text: String
    let size: CGFloat
    @State private var glow = false

    var body: some View {
        Text(text)
            .font(.custom("Georgia-Bold", size: size))
            .tracking(8)
            .foregroundColor(Color(hex: "FAD0D0"))
            .shadow(color: Color(hex: "C0392B").opacity(glow ? 0.9 : 0.4), radius: glow ? 16 : 8)
            .shadow(color: Color(hex: "FF6060").opacity(glow ? 0.5 : 0.2), radius: glow ? 32 : 16)
            .onAppear {
                withAnimation(.easeInOut(duration: 1.4).repeatForever(autoreverses: true)) {
                    glow = true
                }
            }
    }
}

// Chalk-board style panel
struct ChalkPanel<Content: View>: View {
    let content: () -> Content

    init(@ViewBuilder content: @escaping () -> Content) {
        self.content = content
    }

    var body: some View {
        ZStack {
            // Board background
            RoundedRectangle(cornerRadius: 8)
                .fill(Color(hex: "1A0E10"))
                .overlay(
                    RoundedRectangle(cornerRadius: 8)
                        .stroke(Color(hex: "3A2020").opacity(0.8), lineWidth: 1.5)
                )

            // Chalk dust texture overlay
            RoundedRectangle(cornerRadius: 8)
                .fill(Color(hex: "FAF0D8").opacity(0.02))

            content()
                .padding(.horizontal, 20)
                .padding(.vertical, 18)
        }
    }
}

// Chalk text styles
enum ChalkStyle { case display, body, label, caption }

struct ChalkText: View {
    let text: String
    let size: CGFloat
    let style: ChalkStyle

    init(_ text: String, size: CGFloat, style: ChalkStyle) {
        self.text = text
        self.size = size
        self.style = style
    }

    var font: Font {
        switch style {
        case .display: return .custom("Georgia-Bold", size: size)
        case .body:    return .system(size: size, weight: .regular, design: .rounded)
        case .label:   return .system(size: size, weight: .bold)
        case .caption: return .system(size: size, weight: .medium)
        }
    }

    var color: Color {
        switch style {
        case .display: return Color(hex: "FAF0D8")
        case .body:    return Color(hex: "C8A87A").opacity(0.9)
        case .label:   return Color(hex: "C9A84C").opacity(0.8)
        case .caption: return Color(hex: "C8A87A").opacity(0.65)
        }
    }

    var tracking: CGFloat {
        switch style {
        case .label: return 3.5
        case .display: return 0.5
        default: return 0
        }
    }

    var body: some View {
        Text(text)
            .font(font)
            .tracking(tracking)
            .foregroundColor(color)
            .multilineTextAlignment(.center)
            .lineSpacing(4)
            // Subtle chalk roughness
            .shadow(color: Color(hex: "FAF0D8").opacity(0.08), radius: 0.5, x: 0.3, y: 0.3)
    }
}

// ─────────────────────────────────────────────────────────────────
// MARK: - Navigation Controls
// ─────────────────────────────────────────────────────────────────
struct OnboardingNav: View {
    @Binding var page: Int
    let total: Int
    let onNext: () -> Void
    let onSkip: () -> Void

    var isLast: Bool { page == total - 2 } // page 3 = last before auto-page

    var body: some View {
        HStack(alignment: .center) {
            // Skip
            Button(action: onSkip) {
                Text("Skip")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundColor(Color(hex: "C8A87A").opacity(0.5))
            }
            .frame(width: 60)
            .opacity(page == 0 ? 0 : 1)

            Spacer()

            // Dots
            HStack(spacing: 7) {
                ForEach(0..<total, id: \.self) { i in
                    if i < total - 1 {  // don't show dot for the auto page
                        Capsule()
                            .fill(i == page
                                  ? Color(hex: "C9A84C")
                                  : Color(hex: "C8A87A").opacity(0.25))
                            .frame(width: i == page ? 20 : 6, height: 6)
                            .animation(.spring(response: 0.35, dampingFraction: 0.75), value: page)
                    }
                }
            }

            Spacer()

            // Next
            Button(action: onNext) {
                ZStack {
                    if isLast {
                        Capsule()
                            .fill(Color(hex: "C9A84C"))
                            .frame(width: 90, height: 40)
                        Text("Let's Go!")
                            .font(.custom("Georgia-Bold", size: 14))
                            .foregroundColor(Color(hex: "1A0608"))
                    } else {
                        Circle()
                            .fill(Color(hex: "2A1010"))
                            .frame(width: 44, height: 44)
                            .overlay(Circle().stroke(Color(hex: "C9A84C").opacity(0.4), lineWidth: 1))
                        Image(systemName: "arrow.right")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundColor(Color(hex: "C9A84C"))
                    }
                }
            }
            .frame(width: 90)
        }
        .padding(.horizontal, 32)
    }
}
