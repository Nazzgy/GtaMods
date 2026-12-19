# Nightshift Lab 0.1

Soukromý prototyp pro jednoho hráče na Windows x64. VODKA 0.8.1 načte jedinou knihovnu NightshiftLab.dll z mods. Vlastní rozpočet, inventář a pracovníci žijí v profilu modu. Žádné zásahy do uložených pozic, procesu jiné aplikace, herní paměti ani sítě.

## Hratelná smyčka

- F4 otevře či schová panel nad aktivním oknem hry. F1 a F2 cyklicky mění položku, F3 provede zobrazenou akci. Vstup sleduj pouze u aktivní hry a až po uvolnění držené klávesy.
- Garáž, 360 dolarů a dvě fiktivní sady Flux + Nyx. Každá ruční várka spotřebuje sadu až po třetím stisku. Pohyblivý ukazatel, tři odlišné cíle a přesnost určují jakost. Schování před dokončením zruší pokus bez nákladů.
- Dvě až čtyři jednotky Neonu podle vybavení. Prodej všeho podle jakosti, bonus za průměr alespoň 85. Nákup až dvou sad podle místa a rozpočtu. Vždy musí zbýt cesta k další várce.
- Přesun do dílny a haly zachová inventář. Větší prostory dovolují přidat vybavení a najmout dalšího člověka. Směna běží i se skrytým panelem při aktivním okně hry. Jedna nebo dvě osoby, mzda pouze za hotovou várku. Bez zásob, místa nebo peněz se výroba zastaví. Při ručním pokusu má hráč přednost.
- Verze uložených dat, kontrola integrity a rozsahů, atomický zápis do vlastního adresáře a záloha posledního ověřeného stavu. Neúspěšný zápis nesmí potvrdit transakci. Čas neúplné směny je pouze v paměti.
- Ověření přes CTest zahrnuje pravidla, ukládání, načtení knihovny bez hry a vykreslení do obrázku. Herní test vyžaduje samostatné spuštění hry.
