# Rates

A currency converter for iOS, built as a modular SwiftUI app. You can ask it questions in your own words, such as *"I'm off to Istanbul with a hundred quid, how much lira is that?"*. **Apple's on-device foundation model** understands the question, so nothing leaves the phone.

Rates are the European Central Bank reference rates, served by [frankfurter.dev](https://frankfurter.dev).

[![CI](https://github.com/parstuncel/rates-ios/actions/workflows/ci.yml/badge.svg)](https://github.com/parstuncel/rates-ios/actions/workflows/ci.yml)
![Swift 6](https://img.shields.io/badge/Swift-6-orange)
![iOS 17+](https://img.shields.io/badge/iOS-17%2B-blue)

📝 **Write-up:** [Rules First, Model Second: Adding On-Device AI to a SwiftUI App](https://pars-tuncel.medium.com/rules-first-model-second-adding-on-device-ai-to-a-swiftui-app-cfe281db2f29) explains the smart input design on Medium.

| Converter | Asked in plain English | Dark mode |
|---|---|---|
| <img src="docs/main.png" width="250"> | <img src="docs/ai.png" width="250"> | <img src="docs/dark.png" width="250"> |

| Update available | Update required |
|---|---|
| <img src="docs/update-hint.png" width="250"> | <img src="docs/update-required.png" width="250"> |

## What it demonstrates

- **Modular architecture with Swift Package Manager.** Six modules with one-way dependencies. The app target is only a composition root.
- **On-device AI with a deterministic fallback.** A rule-based parser handles common phrasings instantly. Only text it cannot read goes to the Foundation Models framework. The model uses guided generation (`@Generable`), so it fills typed fields instead of free text. On devices without Apple Intelligence the app keeps working with the rules alone.
- **Certificate pinning.** The app pins the SPKI keys of the intermediate and root CAs, after normal chain validation. Routine certificate renewals keep working. Tests check the pin computation against `openssl` for EC P-256, EC P-384 and RSA-2048 keys.
- **Offline first.** The repository uses stale-while-revalidate as an `AsyncThrowingStream`. It shows cached rates immediately and fetches fresh ones when the cache is old. If the network fails, it keeps the cached rates on screen and shows an offline badge.
- **Resilient networking.** Transient failures (timeouts, 429, 5xx) are retried with exponential backoff. Permanent errors are not retried.
- **Correct money math.** Amounts use `Decimal`, never `Double`. Every currency pair is a cross rate derived from one download.
- **Race-free UI state.** Changing the currency pair cancels any history request still in flight, so a slow response for an old pair can never overwrite the chart.
- **Force and optional updates.** A small JSON policy in this repository sets the minimum and latest version. Below the minimum, the app shows a blocking update screen; below the latest, a dismissible hint. The policy is cached: a fresh copy is reused without a network call, a stale one is refetched, a required update stays required offline, and with no policy and no network the app fails open.
- **CI/CD with fastlane.** GitHub Actions runs the `tests` lane on every push. The `beta` lane builds a signed Release and uploads it to TestFlight, signing with Xcode's cloud-managed signing and an App Store Connect API key, so no certificates live in the repository.
- **Swift 6 language mode** with strict concurrency checking and zero warnings.

## Architecture

```
Rates (app target)             composition root: wires the concrete types together
└── Packages/RatesKit
    ├── ConverterFeature       ConverterViewModel (@MainActor, @Observable) + SwiftUI views
    │   ├── RatesCore          models, FrankfurterAPI, RatesRepository, disk cache
    │   │   └── Networking     HTTPClient, APIClient, RetryPolicy, SPKI pinning
    │   ├── SmartInput         rule-based parser, Foundation Models parser, SmartQueryParser
    │   └── DesignSystem       card style, currency label, change badge
    └── AppUpdate              update policy, cached checker, update screens
        └── Networking
```

| Module | Depends on | Knows about |
|---|---|---|
| `Networking` | — | HTTP, TLS. Nothing about currencies. |
| `RatesCore` | Networking | Rates, the API, caching |
| `SmartInput` | — | Turning text into a conversion query |
| `DesignSystem` | — | Reusable SwiftUI pieces |
| `ConverterFeature` | all of the above | The screen |
| `AppUpdate` | Networking | Whether this version must or may be updated |

Each module builds and tests on its own. `RatesAPI`, `RatesCache` and `ConversionQueryParser` are protocols, so tests swap in stubs without mocking frameworks.

### How a question is answered

```
"a hundred quid in lira"
        │
        ▼
RuleBasedQueryParser ──── understood ───▶ ConversionQuery(100, GBP → TRY)
        │ notUnderstood ("hundred" is not a number it can read)
        ▼
FoundationModelsQueryParser ── @Generable ConversionIntent ──▶ validated against supported codes
```

The rule-based parser works out which currency is the source from where the amount sits, not from word order. So "how many yen is 20 dollars" is read as USD → JPY.

## Running it

Requirements: Xcode 16 or later, iOS 17 or later. The on-device model needs iOS 26 or later on a device with Apple Intelligence enabled.

```bash
git clone https://github.com/parstuncel/rates-ios.git
open rates-ios/Rates.xcodeproj
```

Run the tests:

```bash
cd Packages/RatesKit
swift test
```

There are 58 tests, written with Swift Testing, covering:

- **Networking:** pinning, retry and backoff, request building.
- **Core:** cross rates, rounding, API decoding, every cache and network path of the repository, the disk cache.
- **Smart input:** 13 phrasings, rejections, fallback to the model.
- **View model:** conversion, swapping, queries, offline mode.
- **Updates:** version comparison, required and optional updates, and every cache path of the update checker (fresh, stale, offline, no cache, clock changes).

One integration test runs the real on-device model and is skipped where Apple Intelligence is unavailable, such as on CI.

### With fastlane

```bash
bundle install
bundle exec fastlane tests   # package tests + Simulator build, as on CI
bundle exec fastlane beta    # signed build to TestFlight (needs the secrets below)
```

The [TestFlight workflow](.github/workflows/testflight.yml) runs `beta` by hand or when a `v*` tag is pushed. It needs four repository secrets, described in [`fastlane/Fastfile`](fastlane/Fastfile): `ASC_KEY_ID`, `ASC_ISSUER_ID`, `ASC_KEY_CONTENT` (the base64 `.p8` key) and `TEAM_ID`. Without them the workflow skips the upload instead of failing. The build number is the latest TestFlight build plus one, so uploads never collide.

### Forcing an update

Edit [`config/update-policy.json`](config/update-policy.json) on `main`. Raise `latestVersion` to show the hint, or `minimumVersion` to block older versions. Clients pick up the change within six hours, or at the next launch after that. Debug builds accept `-update-policy available` or `-update-policy required` to preview both screens.

## Notes

- **Pins need maintenance.** Pins are a commitment. If frankfurter.dev moves to a different certificate authority, the pins in `FrankfurterAPI.pins` need an update. That is why they target the CA keys, not the leaf certificate.
- **TestFlight lane not run end to end.** The `beta` lane needs a paid Apple Developer account and App Store Connect access. The `tests` lane runs on every push.
- **On-device model in the Simulator.** It works on the iOS 27.2 Simulator runtime. The iOS 26.5 runtime fails inside the system's safety model (`promptTemplateNotFound`). In that case the app shows its normal "couldn't read that" message, and the rule-based parser still works.

## About

I'm Pars Tuncel, a senior iOS engineer based in Munich. I built Rates to show how I structure a production-style app: modules, testable boundaries, security and offline behavior. I used [Claude Code](https://claude.com/claude-code) as a pair programmer while building it.

[parstuncel.de](https://parstuncel.de) · [LinkedIn](https://www.linkedin.com/in/pars-tuncel)

MIT License
