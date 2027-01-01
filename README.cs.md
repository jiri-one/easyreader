# EasyReader

[English](README.md)

EasyReader je čtečka knih ve formátu EPUB bez ochrany DRM pro Android a Linux. Vznikla pro BOOX Leaf2. Má černobílé rozhraní a po stránkách se listuje i v seznamech. Při spuštění otevře poslední knihu tam, kde jste skončili. Vedle názvu souboru ukazuje, kolik už máte přečteno. Seznam **Rozečtené** v nabídce při čtení i nad soubory slouží k rychlému přepínání mezi knihami. Naposledy čtená je nahoře.

Na Androidu 7.0 nebo novějším s 64bitovým procesorem ARM nainstalujte APK z [posledního vydání](https://github.com/jiri-one/easyreader/releases/latest). Povolte přístup k souborům a knihy uložte do složky `Books` ve sdíleném úložišti. Na Linuxu čtečka hledá nejdřív `~/Books`, potom `~/Knihy` a nakonec složku Dokumenty. V **Nastavení** můžete vybrat jinou složku. Knihu lze otevřít i ze správce souborů.

V nabídce **Nastavení → Jazyk aplikace** vyberte češtinu nebo angličtinu. Výchozí volba **Podle systému** převezme jazyk zařízení.

Písmo, řádkování, mezery mezi slovy, okraje, zarovnání a dělení slov platí pro všechny knihy. Řádek dole ukazuje hodiny, stránku v rámci kapitoly a postup celou knihou v procentech nebo jako číslo stránky. Každou část lze vypnout. Řádek je vidět stále, nebo se ukáže až po klepnutí na dolní okraj. Na výběr jsou čtyři přibalená písma a systémová písma s českými znaky. Na Androidu můžete přidat soubory TTF nebo OTF do složky `Fonts` ve sdíleném úložišti.

Na BOOX Leaf2 s firmwarem 4.0.2 může během spánku zůstat na displeji obálka naposledy otevřené knihy místo obrázku od BOOX. Zapnete ji v **Nastavení → Obálka při uspání**. Musí běžet aplikace [Shizuku](https://shizuku.rikka.app/) a mít povolený EasyReader. Obrázek od BOOX vypnete příkazem `adb shell settings put secure doze_enabled 0`. Funguje, dokud je EasyReader otevřený nebo běží na pozadí.

## Ovládání

- Klepnutím na pravou polovinu nebo tahem doleva otočíte stránku dopředu. Klepnutím vlevo nebo tahem doprava se vrátíte. Listovat lze i tlačítky pro stránky a hlasitost, šipkami a kolečkem myši. Když zařízení otočíte vzhůru nohama, otočí se s textem i dotyky a tlačítka.
- Klepnutím na horní okraj, tahem dolů nebo klávesou `M` či `F10` otevřete nabídku knih, rozečtených knih, obsahu a nastavení. Tlačítko Zpět nebo `Esc` zavře panel, vrátí vás z odkazu nebo otevře seznam knih.
- Klepnutím na číslo poznámky přejdete k poznámce. Ve většině knih vás klepnutí na číslo u ní vrátí zpátky. Po každém skoku se můžete vrátit i klepnutím na horní okraj a volbou **Zpět**. V nabídce zůstane, dokud se nevrátíte nebo neotočíte dalších 50 stránek, i když knihu mezitím zavřete.
- Podržením prstu na slově vyvoláte slovník. Tažením vyberete delší text. Je k tomu potřeba EasyDict s rozhraním pro čtečku (na Linuxu `easydict-api`). Pro překlad textu bez připojení si v EasyDictu stáhněte model pro příslušný směr překladu.
- V knize listujete také mezerníkem a kombinací `Shift+mezerník`. `Home` a `End` přejdou na začátek a konec knihy, `T` otevře obsah, `R` rozečtené knihy, `I` ukáže skrytý řádek dole, `+` a `-` mění velikost písma. `F11` na Linuxu přepíná zobrazení přes celou obrazovku.
- V seznamu přejdete tahem nahoru nebo doleva na další stránku, tahem dolů nebo doprava na předchozí. Klávesou `Tab` vyberete řádek a klávesou `Enter` ho otevřete.

## Sestavení

Použijte Flutter 3.50.4. Na Linuxu jsou potřeba vývojové balíčky GTK 3 a Fontconfig, Clang, CMake, Ninja a pkg-config. Pro Android potřebujete Android SDK a JDK 17.

```sh
cd app
flutter pub get
flutter test
flutter build linux --release
flutter build apk --release --split-per-abi --target-platform android-arm64
```

Pro podpis vlastním klíčem vyplňte v souboru `app/android/key.properties` hodnoty `storeFile`, `storePassword`, `keyAlias` a `keyPassword`. Bez něj Gradle použije ladicí klíč. Skript `scripts/android_release.sh` spuštěný z kořene repozitáře sestaví APK pro arm64 pouze s klíčem pro vydání.

Na Linuxu přidá příkaz `python3 scripts/linux_desktop.py --install` do `~/.local` položku nabídky aplikací a příkaz `easyreader`. Ponechte repozitář na místě. Při změně zdrojových souborů uložených v Gitu spouštěč aplikaci znovu sestaví. Při chybě použije poslední úspěšné sestavení. Volba `--build-only` sestaví aplikaci bez instalace. Příkaz `easyreader SOUBOR` otevře knihu v již otevřeném okně.

## Licence

EasyReader je dostupný pod licencí [GNU GPL v3](LICENSE). Písma Literata, Bitter, Noto Serif a Atkinson Hyperlegible Next mají licenci SIL Open Font License, rozhraní Shizuku má licenci MIT. [Všechny licence](app/assets/licenses/) najdete i v **Nastavení → O aplikaci → Licence**. Písma znovu vytvoříte příkazem `python3 scripts/fonts.py` s knihovnou fontTools, ikony skriptem `branding/generate.sh` s nástrojem rsvg-convert.
