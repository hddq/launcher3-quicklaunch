# Launcher3 QuickLaunch

An Xposed module that lets you press **Enter** in Launcher3's app drawer search to instantly launch the first search result.

This replicates the behavior proposed in [LineageOS Gerrit patch #489879](https://review.lineageos.org/c/LineageOS/android_packages_apps_Launcher3/+/489879) without needing to compile a custom ROM.

## Download

<p align="center">
  <a href="https://f-droid.org/packages/org.hddq.launcher3.quicklaunch"><img src="assets/badges/get-it-on-fdroid.png" alt="Get it on F-Droid" height="40"></a>&nbsp;
  <a href="https://github.com/hddq/launcher3-quicklaunch/releases"><img src="assets/badges/get-it-on-github.svg" alt="Get it on GitHub" height="40"></a>&nbsp;
  <a href="https://apps.obtainium.imranr.dev/redirect?r=obtainium://app/%7B%22id%22%3A%22org.hddq.launcher3.quicklaunch%22%2C%22url%22%3A%22https%3A%2F%2Fgithub.com%2Fhddq%2Flauncher3-quicklaunch%22%2C%22author%22%3A%22hddq%22%2C%22name%22%3A%22Launcher3%20QuickLaunch%22%7D"><img src="assets/badges/get-it-on-obtainium.png" alt="Get it on Obtainium" height="40"></a>
</p>

<p align="center">
  Official F-Droid updates may be delayed. For instant updates directly from CI, <a href="https://fdroid.link/#https://fdroid.hddq.org/repo?fingerprint=A0B4263C095D99C34423F4171D458930CD4167C154A79D38DFC9F6EC0925A595">add the custom repository</a>
</p>

## Requirements
* **Root Access**
* **Xposed Framework** 
  * *Recommended:* [JingMatrix/Vector](https://github.com/JingMatrix/Vector)
* **Tested on:** Launcher3 on LineageOS 22.2, 23.2 & 24.0

## Installation & Usage
1. Download the latest `app-release.apk` from the [Releases page](https://github.com/hddq/launcher3-quicklaunch/releases).
2. Install the APK on your device.
3. Open your LSPosed manager (or Vector manager) and go to the **Modules** tab.
4. Enable **Launcher3 QuickLaunch**.
5. Launcher3 (`com.android.launcher3`) should be automatically checked in the module scope.
6. **Force stop** the Launcher3 process (or simply reboot your device) to apply the hook.
7. Open your app drawer, type an app name, and hit Enter!

## Building from source
```bash
./gradlew assembleDebug
```
