# NIGHTSHIFT LAB | 0.1

Singleplayerový mod pro VODKA 0.8.1 na Windows x64. Začínáš ve staré garáži s 360 dolary a dvěma sadami materiálu. První verze simuluje celý podnik v českém panelu nad oknem hry. Peníze, místa, vybavení a zaměstnanci patří pouze k tomuto profilu modu. Budovy ani postavy se zatím neobjeví ve 3D světě. Hra se při otevření panelu nepozastavuje.

## První várka

1. V launcheru otevři **Mods**. Povol **Native mods** a **NightshiftLab.dll**. Přepínej při vypnuté hře. Změna se projeví při příštím startu.
2. Po načtení singleplayeru stiskni **F4**. Panel začíná na položce **Výroba**.
3. **F3** spustí pokus. Při průchodu bílé rysky zeleným polem vždy krátce stiskni a uvolni **F3**. Po třetím zásahu se odečte sada a hotový Neon se uloží do skladu. F4 před posledním zásahem výrobu zruší bez ztráty sady.
4. Dvakrát stiskni **F2** pro přechod na **Prodej**, potom **F3** pro prodej všech zásob Neonu. Při průměrné jakosti alespoň 85 % získáš bonus 15 %.
5. Přes **F1** se vrať do **Zásobování**. F3 koupí až dvě sady fiktivních materiálů Flux a Nyx podle místa a rozpočtu. Každá stojí 80 dolarů.

F1 a F2 cyklicky vybírají položku, F3 provede zobrazenou akci, F4 panel skryje. Klávesy se sledují jen při aktivním herním okně. Pokud máš vlastní vazby F1 až F4, mohou se současně ozvat i funkce hry.

## Rozvoj podniku

| Prostory | Cena přesunu | Sady | Kapacita Neonu | Zaměstnanci |
|---|---:|---:|---:|---:|
| Stará garáž | na začátku | 4 | 8 | 0 |
| Dílna u přístavu | $900 | 8 | 16 | 1 |
| Průmyslová hala | $3 200 | 16 | 24 | 2 |

- **Vybavení** zlepší výnos ze dvou na tři a pak čtyři kusy. Pult stojí $420, linka $1 350. Na linku potřebuješ alespoň dílnu. Při stěhování si vybavení i zásoby ponecháš.
- **Nábor** odemkne Miu za $550 a Lea za $900. První pracovník zvládne várku za 60 sekund, oba společně za 30 sekund.
- **Směna** se spouští samostatně. Mzda týmu je $45 za hotovou várku. Bez zásob, volného místa nebo peněz na mzdu se směna pozastaví. Po doplnění pokračuje. Ruční výroba má přednost.
- Čas směny běží i se skrytým panelem při aktivním okně hry včetně herních nabídek. Po přepnutí do jiné aplikace se počítání zastaví a panel se skryje. Při vypnutí hry se rozpracovaný čas směny zahodí.

## Soubory a obnova

V kořeni složky `mods` stačí jediný soubor `NightshiftLab.dll`. Pokud je už v seznamu, druhou kopii nepřidávej. Po ruční instalaci použij v launcheru **Mods → Refresh**. Samostatný ASI loader ani VISE nejsou potřeba. Viz [dokumentace VODKA 0.8.1](https://github.com/skuza-oss/vodka/blob/v0.8.1/README.md#mods).

- `mods\NightshiftLab\save.txt` vznikne po první dokončené akci a sdílí se mezi pozicemi hry. Po úspěšných změnách se aktualizuje automaticky.
- `save.bak` obsahuje předchozí ověřený stav. Pokud hlavní soubor nepůjde přečíst, zkusí se záloha. Při poškození obou souborů se zápis zablokuje. Pro nový profil při vypnuté hře přejmenuj složku `NightshiftLab` a ponech ji jako zálohu.
- `status.log` vzniká ve stejné složce. Řádek `ready | F4` potvrzuje inicializaci knihovny. Při chybě načítání se podívej do **System → Logs**. Jestli panel nevidíš, ověř aktivní okno hry a režim v okně nebo bez rámečku.
- Mod neobsahuje herní soubory. Nepoužívá síť, neupravuje paměť hry, zůstatek postavy ani soubory uložených pozic GTA. Je určen pro singleplayer.

## Sestavení ze zdrojového kódu

V adresáři s CMakeLists.txt spusť následující příkazy. Použij CMake 3.21+ a Visual Studio s C++ a Windows SDK.

```powershell
cmake -S . -B build -A x64
cmake --build build --config Release --parallel 4
ctest --test-dir build -C Release --output-on-failure
```

Výsledkem je `build\Release\NightshiftLab.dll`. Knihovna používá statický C++ runtime a systémové knihovny Windows. VODKA ponechává nativní mody načtené po dobu běhu procesu. Knihovnu za běhu neodpojuj.

Testy ověřují ekonomiku a postup, ukládání a obnovu, ovládání, generování náhledů, vykreslení do skrytého okna na různých souřadnicích, načtení DLL samostatným procesem a souvislý průchod od první várky po automatickou směnu. Náhledy v `build\preview` používají stejný vykreslovací kód jako mod. Samotné zobrazení nad spuštěnou hrou je potřeba ověřit ve hře.
