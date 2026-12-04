import SwiftUI

struct BoothOnboardingView: View {
    var onComplete: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @EnvironmentObject private var revenueCat: RevenueCatManager
    @AppStorage("booth_default_filter") private var savedFilter = PhotoFilter.natural.rawValue
    @AppStorage("booth_default_layout") private var savedLayout = StripLayout.classic4.rawValue
    @State private var page = 0
    @State private var selectedFilter = PhotoFilter.natural
    @State private var selectedLayout = StripLayout.classic4

    private let pageCount = 3

    var body: some View {
        ZStack {
            Color.boothCream.ignoresSafeArea()

            VStack(spacing: 0) {
                header

                TabView(selection: $page) {
                    welcomePage.tag(0)
                    howItWorksPage.tag(1)
                    preferencesPage.tag(2)
                }
                .tabViewStyle(.page(indexDisplayMode: .never))
                .animation(reduceMotion ? .easeOut(duration: 0.12) : .easeInOut(duration: 0.22), value: page)

                footer
            }
            .padding(.horizontal, 22)
        }
        .onAppear {
            selectedFilter = PhotoFilter(rawValue: savedFilter) ?? .natural
            if revenueCat.hasCheckedEntitlements && !revenueCat.hasPremium && selectedFilter.requiresPremium {
                selectedFilter = .natural
            }
            selectedLayout = StripLayout(rawValue: savedLayout) ?? .classic4
        }
        .onChange(of: revenueCat.hasCheckedEntitlements) { _, isLoaded in
            if isLoaded && !revenueCat.hasPremium && selectedFilter.requiresPremium {
                selectedFilter = .natural
            }
        }
    }

    private var header: some View {
        HStack(spacing: 10) {
            ZStack {
                RoundedRectangle(cornerRadius: 11)
                    .fill(Color.boothAction)
                    .frame(width: 36, height: 36)
                Image(systemName: "camera.aperture")
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(Color.boothActionText)
            }

            VStack(alignment: .leading, spacing: 1) {
                Text("PHOTO BOOTH")
                    .font(.custom("Georgia-Bold", size: 13))
                    .tracking(1.8)
                    .foregroundStyle(Color.boothRedDeep)
                Text("YOUR POCKET STUDIO")
                    .font(.system(size: 8, weight: .semibold))
                    .tracking(1.8)
                    .foregroundStyle(Color.boothBrown.opacity(0.7))
            }

            Spacer()

            if page < pageCount - 1 {
                Button("Skip") { finish() }
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(Color.boothBrown.opacity(0.78))
                    .frame(minWidth: BoothSpacing.minimumTapTarget, minHeight: BoothSpacing.minimumTapTarget)
                    .contentShape(Rectangle())
                    .accessibilityHint("Open the photo booth with the default setup")
            }
        }
        .padding(.top, 8)
        .padding(.bottom, 4)
    }

    private var welcomePage: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Good nights,\nkept close.")
                        .font(BoothType.editorial(37, relativeTo: .largeTitle))
                        .tracking(-0.8)
                        .lineSpacing(-1)
                        .foregroundStyle(Color.boothInk)
                        .fixedSize(horizontal: false, vertical: true)

                    Text("A little photo booth for the people and moments you want to remember.")
                        .font(.body)
                        .lineSpacing(3)
                        .foregroundStyle(Color.boothBrown.opacity(0.88))
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.top, 14)

                Image("BoothWelcome")
                    .resizable()
                    .scaledToFill()
                    .frame(maxWidth: .infinity)
                    .frame(height: 335)
                    .clipped()
                    .overlay(alignment: .bottom) {
                        LinearGradient(
                            colors: [.clear, Color.black.opacity(0.65)],
                            startPoint: .center,
                            endPoint: .bottom
                        )
                    }
                    .overlay(alignment: .bottomLeading) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("A GOOD TIME, IN FOUR FRAMES")
                                .font(.system(size: 9, weight: .bold))
                                .tracking(1.8)
                            Text("Strike a pose. Keep the memory.")
                                .font(BoothType.editorial(17, relativeTo: .headline))
                        }
                        .foregroundStyle(.white)
                        .padding(18)
                    }
                    .overlay(alignment: .topTrailing) {
                        Image(systemName: "sparkle")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(Color.boothActionText)
                            .padding(11)
                            .background(Color.boothOverlay.opacity(0.45), in: Circle())
                            .padding(14)
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).stroke(.white.opacity(0.75), lineWidth: 1))
                    .shadow(color: Color.boothInk.opacity(0.14), radius: 20, x: 0, y: 10)
                    .accessibilityLabel("Two friends laughing together in a warm vintage photo booth")

                HStack(spacing: 8) {
                    Image(systemName: "film")
                        .foregroundStyle(Color.boothRed)
                    Text("A familiar little ritual, ready whenever you are.")
                        .foregroundStyle(Color.boothBrown.opacity(0.82))
                }
                .font(.system(size: 12, weight: .medium))
                .padding(.bottom, 10)
            }
            .padding(.top, 8)
        }
    }

    private var howItWorksPage: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 15) {
                pageIntro(
                    eyebrow: "THE PHOTO BOOTH",
                    title: "Four frames.\nOne good story.",
                    detail: "A quick countdown catches the laughs between the poses."
                )
                .padding(.top, 16)

                SampleStripPreview(isActive: page == 1)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 3)

                HStack(spacing: 8) {
                    onboardingStep("01", "Pose")
                    onboardingStep("02", "Countdown")
                    onboardingStep("03", "Keep it")
                }
                .padding(.bottom, 14)
            }
        }
    }

    private var preferencesPage: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 20) {
                pageIntro(
                    eyebrow: "YOUR FIRST SESSION",
                    title: "Make the booth\nyours.",
                    detail: "Pick a starting look and how many frames you want. Change either one whenever you like."
                )
                .padding(.top, 24)

                VStack(alignment: .leading, spacing: 12) {
                    sectionLabel("STARTING FILTER")
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 9) {
                        ForEach(PhotoFilter.allCases) { filter in
                            Button {
                                let applyFilter: @MainActor @Sendable () -> Void = {
                                    Haptics.shared.selection()
                                    withAnimation(.spring(response: 0.28, dampingFraction: 0.82)) {
                                        selectedFilter = filter
                                    }
                                }
                                if filter.requiresPremium {
                                    revenueCat.requestPremiumAccess(onUnlock: applyFilter)
                                } else {
                                    applyFilter()
                                }
                            } label: {
                                HStack(spacing: 7) {
                                    Circle()
                                        .fill(filter.accent)
                                        .frame(width: 9, height: 9)
                                    Text(filter.rawValue)
                                        .font(.system(size: 11, weight: selectedFilter == filter ? .semibold : .medium))
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.85)
                                    if filter.requiresPremium && !revenueCat.hasPremium {
                                        Image(systemName: "lock.fill")
                                            .font(.system(size: 8, weight: .semibold))
                                            .foregroundStyle(Color.boothBrown.opacity(0.55))
                                    }
                                    Spacer(minLength: 0)
                                }
                                .foregroundStyle(selectedFilter == filter ? Color.boothRedDeep : Color.boothBrown)
                                .padding(.horizontal, 9)
                                .frame(minHeight: 44)
                                .background(selectedFilter == filter ? Color.boothRed.opacity(0.09) : Color.boothPaper, in: RoundedRectangle(cornerRadius: 12))
                                .overlay(RoundedRectangle(cornerRadius: 12).stroke(selectedFilter == filter ? Color.boothRed.opacity(0.42) : Color.boothBrown.opacity(0.09), lineWidth: 1))
                            }
                            .buttonStyle(.plain)
                            .accessibilityAddTraits(selectedFilter == filter ? .isSelected : [])
                        }
                    }
                }
                .padding(16)
                .background(Color.boothPaper, in: RoundedRectangle(cornerRadius: 20))

                VStack(alignment: .leading, spacing: 12) {
                    HStack(alignment: .firstTextBaseline) {
                        sectionLabel("STRIP LENGTH")
                        Spacer()
                        Text("\(selectedLayout.count) frames")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(Color.boothRed)
                    }

                    HStack(spacing: 9) {
                        ForEach(StripLayout.allCases) { layout in
                            Button {
                                Haptics.shared.selection()
                                withAnimation(.spring(response: 0.28, dampingFraction: 0.82)) {
                                    selectedLayout = layout
                                }
                            } label: {
                                VStack(spacing: 8) {
                                    Image(systemName: layout.icon)
                                        .font(.system(size: 19, weight: .medium))
                                    Text(layout.rawValue)
                                        .font(.system(size: 11, weight: .semibold))
                                }
                                .foregroundStyle(selectedLayout == layout ? Color.boothRedDeep : Color.boothBrown.opacity(0.8))
                                .frame(maxWidth: .infinity)
                                .frame(height: 76)
                                .background(selectedLayout == layout ? Color.boothRed.opacity(0.09) : Color.boothPaper, in: RoundedRectangle(cornerRadius: 15))
                                .overlay(RoundedRectangle(cornerRadius: 15).stroke(selectedLayout == layout ? Color.boothRed.opacity(0.42) : Color.boothBrown.opacity(0.09), lineWidth: 1))
                            }
                            .buttonStyle(.plain)
                            .accessibilityAddTraits(selectedLayout == layout ? .isSelected : [])
                        }
                    }
                }
                .padding(16)
                .background(Color.boothPaper, in: RoundedRectangle(cornerRadius: 20))
                .padding(.bottom, 14)
            }
        }
    }

    private var footer: some View {
        VStack(spacing: 16) {
            HStack(spacing: 6) {
                ForEach(0..<pageCount, id: \.self) { index in
                    Capsule()
                        .fill(index == page ? Color.boothRed : Color.boothBrown.opacity(0.18))
                        .frame(width: index == page ? 22 : 6, height: 6)
                }
            }
            .accessibilityLabel("Step \(page + 1) of \(pageCount)")

            Button(action: advance) {
                HStack(spacing: 9) {
                    Text(page == pageCount - 1 ? "Open the photo booth" : "Continue")
                        .font(.headline.weight(.semibold))
                    Image(systemName: page == pageCount - 1 ? "camera.fill" : "arrow.right")
                        .font(.system(size: 14, weight: .semibold))
                }
                .foregroundStyle(Color.boothActionText)
                .frame(maxWidth: .infinity)
                .frame(height: 54)
                .background(Color.boothAction, in: RoundedRectangle(cornerRadius: 17, style: .continuous))
            }
            .buttonStyle(BoothPressStyle())
        }
        .padding(.top, 12)
        .padding(.bottom, 8)
        .background(Color.boothCream)
    }

    private func pageIntro(eyebrow: String, title: String, detail: String) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            Text(eyebrow)
                .font(.system(size: 10, weight: .bold))
                .tracking(2.4)
                .foregroundStyle(Color.boothRed)
            Text(title)
                .font(BoothType.editorial(34, relativeTo: .largeTitle))
                .tracking(-0.5)
                .lineSpacing(-1)
                .foregroundStyle(Color.boothInk)
                .fixedSize(horizontal: false, vertical: true)
            Text(detail)
                .font(.body)
                .lineSpacing(3)
                .foregroundStyle(Color.boothBrown.opacity(0.86))
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func sectionLabel(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 9, weight: .bold))
            .tracking(2)
            .foregroundStyle(Color.boothBrown.opacity(0.72))
    }

    private func onboardingStep(_ number: String, _ title: String) -> some View {
        HStack(spacing: 7) {
            Text(number)
                .font(.system(size: 9, weight: .bold, design: .rounded))
                .foregroundStyle(Color.boothRed)
            Text(title)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Color.boothInk)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 12)
        .background(Color.boothPaper, in: Capsule())
    }

    private func advance() {
        Haptics.shared.impact(.light)
        if page < pageCount - 1 {
            withAnimation(reduceMotion ? .easeOut(duration: 0.12) : .easeInOut(duration: 0.24)) { page += 1 }
        } else {
            finish()
        }
    }

    private func finish() {
        savedFilter = selectedFilter.requiresPremium && !revenueCat.hasPremium
            ? PhotoFilter.natural.rawValue
            : selectedFilter.rawValue
        savedLayout = selectedLayout.rawValue
        UserDefaults.standard.set(true, forKey: "booth_onboarding_done")
        onComplete()
    }
}

private struct SampleStripPreview: View {
    let isActive: Bool
    private let frames = ["BoothDemoFrameOne", "BoothDemoFrameTwo", "BoothDemoFrameThree", "BoothDemoFrameFour"]
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var revealedCount = 0
    @State private var printed = false

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 4) {
                perforations
                Spacer(minLength: 6)
                Text("PHOTO BOOTH")
                    .font(BoothType.editorial(8, relativeTo: .caption))
                    .tracking(1.5)
                    .foregroundStyle(.white)
                    .lineLimit(1)
                Spacer(minLength: 6)
                perforations
            }
            .padding(.horizontal, 10)
            .frame(height: 31)
            .background(Color.boothAction)

            VStack(spacing: 5) {
                ForEach(frames.indices, id: \.self) { index in
                    Image(frames[index])
                        .resizable()
                        .scaledToFill()
                        .frame(width: 142, height: 73)
                        .clipped()
                        .overlay(alignment: .topTrailing) {
                            if index == 3 {
                                Image(systemName: "sparkle")
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundStyle(.white)
                                    .shadow(color: .black.opacity(0.55), radius: 4)
                                    .padding(7)
                            }
                        }
                        .clipShape(RoundedRectangle(cornerRadius: 3))
                        .opacity(index < revealedCount ? 1 : 0.2)
                        .scaleEffect(index < revealedCount ? 1 : 0.94)
                        .blur(radius: index < revealedCount ? 0 : 2)
                        .animation(.easeOut(duration: 0.32), value: revealedCount)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(Color(hex: "F4EBDD"))

            HStack(spacing: 4) {
                perforations
                Spacer(minLength: 6)
                Text("A NIGHT TO REMEMBER")
                    .font(.system(size: 7, weight: .bold))
                    .tracking(1.1)
                    .foregroundStyle(.white.opacity(0.9))
                    .lineLimit(1)
                Spacer(minLength: 6)
                perforations
            }
            .padding(.horizontal, 10)
            .frame(height: 28)
            .background(Color.boothAction)
        }
        .frame(width: 168)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(.white.opacity(0.85), lineWidth: 1))
        .shadow(color: Color.boothInk.opacity(0.2), radius: 16, x: 0, y: 10)
        .rotationEffect(reduceMotion ? .zero : .degrees(1.5))
        .offset(y: reduceMotion || printed ? 0 : -24)
        .opacity(printed ? 1 : 0)
        .task(id: isActive) {
            guard isActive else { return }
            revealedCount = 0
            printed = false
            if reduceMotion {
                printed = true
                revealedCount = frames.count
                return
            }
            try? await Task.sleep(nanoseconds: 120_000_000)
            guard !Task.isCancelled else { return }
            withAnimation(.spring(response: 0.65, dampingFraction: 0.82)) {
                printed = true
            }
            for count in 1...frames.count {
                try? await Task.sleep(nanoseconds: 170_000_000)
                guard !Task.isCancelled else { return }
                withAnimation(.easeOut(duration: 0.3)) {
                    revealedCount = count
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Sample photo strip with four candid portraits")
    }

    private var perforations: some View {
        HStack(spacing: 3) {
            ForEach(0..<3, id: \.self) { _ in
                RoundedRectangle(cornerRadius: 1)
                    .fill(Color.boothRedDeep)
                    .frame(width: 7, height: 5)
            }
        }
    }
}
