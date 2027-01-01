# EasyReader

[Česky](README.cs.md)

EasyReader reads EPUB books without DRM on Android and Linux. It was designed for the BOOX Leaf2. The black-and-white interface uses whole pages, including in lists. The app opens the last book where you left off and shows progress beside each filename. **In progress**, in the reader menu and above the files, switches quickly between the books you have started. The last one read comes first.

On Android 7.0 or newer with a 64-bit ARM processor, install the APK from the [latest release](https://github.com/jiri-one/easyreader/releases/latest). Allow file access and put books in `Books` in shared storage. On Linux, EasyReader looks for `~/Books`, then `~/Knihy`, then the Documents folder. Choose a different folder in **Settings** or open an EPUB from a file manager.

In **Settings → App language**, choose Čeština or English, or leave **System** selected to follow the device language.

The font, line and word spacing, margins, justification and hyphenation apply to all books. The bottom line shows the clock, the page within the chapter and the progress through the whole book as a percentage or a page number. Each part can be switched off. The line stays visible or appears after a tap at the bottom edge. EasyReader offers four built-in fonts and installed fonts with Czech letters. On Android you can also put TTF or OTF files in the shared `Fonts` folder.

On a BOOX Leaf2 with firmware 4.0.2, the cover of the last opened book can stay on the sleeping screen instead of the BOOX picture. Switch it on in **Settings → Cover while asleep**. It needs [Shizuku](https://shizuku.rikka.app/) running with EasyReader allowed, and the BOOX picture switched off by `adb shell settings put secure doze_enabled 0`. It works while EasyReader is open or in the background.

## Controls

- Tap the right half or swipe left to go forward. Tap the left half or swipe right to go back. The page and volume buttons, arrow keys and mouse wheel also turn pages. Turn the device upside down and the touches and page buttons turn with it.
- Tap the top edge, swipe down or press `M` or `F10` for books, books in progress, contents and settings. Back or `Esc` closes the panel, returns from a link or takes you to the books.
- Tap the number of a note to go to the note. In most books, a tap on the number there brings you back. After any jump, you can also tap the top edge and choose **Back**. It stays in the menu until you return or turn 50 more pages, even if you close the book.
- Hold a word to look it up. Drag to select a passage. This needs EasyDict with its reader API (`easydict-api` on Linux). For offline text translation, download the corresponding model in EasyDict.
- In a book, use `Space` and `Shift+Space` to turn pages, `Home` and `End` for the first and last pages, `T` for contents, `R` for books in progress, `I` for the hidden bottom line and `+` or `-` for font size. `F11` toggles full screen on Linux.
- In a list, swipe up or left for the next page, down or right for the previous one. Use `Tab` to focus a row and `Enter` to open it.

## Build

Use Flutter 3.50.4. Linux needs GTK 3 and Fontconfig development files, Clang, CMake, Ninja and pkg-config. Android needs the Android SDK and JDK 17.

```sh
cd app
flutter pub get
flutter test
flutter build linux --release
flutter build apk --release --split-per-abi --target-platform android-arm64
```

For a signed release, put `storeFile`, `storePassword`, `keyAlias` and `keyPassword` in `app/android/key.properties`. Without it Gradle uses a debug key. From the repository root, `scripts/android_release.sh` builds the arm64 APK with a release key only.

On Linux, `python3 scripts/linux_desktop.py --install` adds a menu entry and the `easyreader` command under `~/.local`. Keep the Git checkout in place. The launcher rebuilds from committed sources when they change and keeps the last successful build if an update fails. Use `--build-only` to build without installing. `easyreader FILE` opens a book in the existing window.

## Licences

EasyReader is licensed under the [GNU GPL v3](LICENSE). Literata, Bitter, Noto Serif and Atkinson Hyperlegible Next use the SIL Open Font License, the Shizuku API uses the MIT License. See [all licences](app/assets/licenses/) or **Settings → About → Licences**. To regenerate the assets, run `python3 scripts/fonts.py` with fontTools and `branding/generate.sh` with rsvg-convert.
