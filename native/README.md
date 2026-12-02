# Neutro — Hotwire Native clients

The iOS and Android apps are **Hotwire Native** shells: they render Neutro's
existing web views (server-rendered HTML + Turbo) inside native navigation, so
there is no separate API or duplicated UI. New screens ship by adding web pages
— the apps pick them up automatically.

> **These projects must be created and built in Xcode / Android Studio.** This
> repo can't generate a buildable Xcode `.xcodeproj` or a Gradle project
> headlessly, so this file is the complete, verified setup: create the project
> in the IDE, then paste the code below. The Rails side (path configuration +
> native-aware layout) is already done and tested.

## How the Rails side supports native (already built)

- **Path configuration** — `GET /hotwire/path_configuration.json` (public). It
  tells the apps to present any path ending in `/new` or `/edit` as a **modal**
  (today that means `/documents/new` and `/invitations/new`) and everything else
  as pushed screens. Source: `app/controllers/hotwire/path_configurations_controller.rb`.
- **Native-aware chrome** — the web header is hidden when
  `hotwire_native_app?` is true (the native nav bar replaces it). Source:
  `app/views/layouts/application.html.erb`.

## Running the server for a device/simulator

```bash
bin/dev                       # serves on http://localhost:3000
# For a physical device, bind to the LAN and allow the host:
bin/rails server -b 0.0.0.0   # then add config.hosts << "your-mac.local" in development
```

Base URL to use as the app's start location and path-config URL:

| Client                 | Base URL                  |
| ---------------------- | ------------------------- |
| iOS simulator          | `http://localhost:3000`   |
| Android emulator       | `http://10.0.2.2:3000`    |
| Physical device        | `http://<your-mac-LAN-IP>:3000` |

Plain HTTP in dev needs an ATS exception (iOS `Info.plist`) and
`android:usesCleartextTraffic="true"` (Android manifest). Production is HTTPS, no
exception needed.

---

## iOS (Xcode 15+)

1. **Create** a new iOS App (Swift, Storyboard).
2. **Add the package**: File → Add Package Dependencies →
   `https://github.com/hotwired/hotwire-native-ios`.
3. **Replace `SceneDelegate.swift`** with:

```swift
import HotwireNative
import UIKit

let rootURL = URL(string: "http://localhost:3000")!

class SceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?

    private let navigator = Navigator(configuration: .init(
        name: "main",
        startLocation: rootURL
    ))

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession,
               options connectionOptions: UIScene.ConnectionOptions) {
        // Load Neutro's server-driven path configuration.
        // Verify the exact API against https://native.hotwired.dev/ios/path-configuration
        // for your installed package version.
        Hotwire.loadPathConfiguration(from: [
            .server(URL(string: "http://localhost:3000/hotwire/path_configuration.json")!)
        ])

        window?.rootViewController = navigator.rootViewController
        navigator.start()
    }
}
```

---

## Android (Android Studio)

1. **Create** an empty Views Activity project (Kotlin).
2. **Add dependencies** to the app module's `build.gradle.kts` (pin the latest
   from https://github.com/hotwired/hotwire-native-android/releases):

```kotlin
dependencies {
    implementation("dev.hotwire:core:<latest-version>")
    implementation("dev.hotwire:navigation-fragments:<latest-version>")
}
```

3. **Add internet permission** above `<application>` in `AndroidManifest.xml`:

```xml
<uses-permission android:name="android.permission.INTERNET"/>
```

4. **`res/layout/activity_main.xml`** — host for the navigator:

```xml
<?xml version="1.0" encoding="utf-8"?>
<androidx.fragment.app.FragmentContainerView
    xmlns:android="http://schemas.android.com/apk/res/android"
    xmlns:app="http://schemas.android.com/apk/res-auto"
    android:id="@+id/main_nav_host"
    android:name="dev.hotwire.navigation.navigator.NavigatorHost"
    android:layout_width="match_parent"
    android:layout_height="match_parent"
    app:defaultNavHost="false" />
```

5. **`MainActivity.kt`** — extend `HotwireActivity`:

```kotlin
class MainActivity : HotwireActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        setContentView(R.layout.activity_main)

        // Load Neutro's server-driven path configuration.
        // Verify the exact API against https://native.hotwired.dev/android/path-configuration
        // for your installed dependency version.
        Hotwire.loadPathConfiguration(
            context = this,
            location = PathConfiguration.Location(
                remoteFileUrl = "http://10.0.2.2:3000/hotwire/path_configuration.json"
            )
        )
    }

    override fun navigatorConfigurations() = listOf(
        NavigatorConfiguration(
            name = "main",
            startLocation = "http://10.0.2.2:3000",
            navigatorHostId = R.id.main_nav_host
        )
    )
}
```

---

## Recommended layout

Keep each native app in its own repo (`neutro-ios`, `neutro-android`) or as a
git submodule — they have their own toolchains and release cadence. This folder
documents the integration contract with the Rails server; it is not itself a
buildable app.

## Docs

- iOS: https://native.hotwired.dev/ios/getting-started
- Android: https://native.hotwired.dev/android/getting-started
- Path configuration: https://native.hotwired.dev/overview/path-configuration
