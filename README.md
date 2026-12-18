# Projekt Fastnet

Dokumentation af opsætningen af den fysiske fastnettelefon i Jægerstuen, både hardware og konfiguration af Asterisk (RasPBX).

## Overblik

Jægerstuens fastnettelefon <-> vilkårlig mobiltelefon:

```
[Gammel fastnettelefon] -- trebenet telefonstikprop
        |
        |   RJ11 (telefonstik -> fastnetstik-adapter)
        v
[RJ45]  -- fastnettelefon kobles til FXS-porten i ATA-modemmet
        |
        |   ATA-modemmet tages op til en netværksport i Raspberry Pi
        v
[Raspberry Pi (RasPBX installeret)]
        |
        |   anden netværksport -> internettet
        v
[RasPBX / Asterisk]
        |   - lokal telefon = extension i Asterisk
        |   - IVR-menu: 1 = Jægerstuen, 2 = Stregsystemet, 3 = Forstyrrelsen
        |   - indkommende opkald -> IVR-menu
        |   - privat fastnet-udbyder (fx viptel.dk) = primær SIP-trunk
        v
[viptel.dk el. lign.]
        |   - modtager opkald fra Asterisk -> viderestiller til Danmarks mobilnet
        |   - modtager opkald fra mobilnettet -> sendes til Asterisk
        v
[Mobiltelefon] -- ringer op / bliver ringet op
```

---

## Hardware

Den fysiske sammensætning af komponenter fra fastnettelefon til internettet og anvendt udstyr.

### Sammensætning

1. Gammel fastnettelefon
   - Trebenet telefonstikprop (telefonstik der normalt sættes direkte i væggen)
2. Telefonstik -> fastnetkabel (-> RJ11)
   - Ekstra fysisk stikprop der oversætter telefonstik til fastnetkabel (til RJ11-forbindelsen mellem telefon og adapter)
3. Fastnettelefon -> ATA-modem (-> RJ45)
   - Telefonen kobles til FXS-porten i ATA-modemmet
4. ATA-modem -> Raspberry Pi
   - ATA-modemmet kobles til en netværksport på Raspberry Pi.
5. Raspberry Pi -> internettet
   - Anden netværksport på Raspberry Pi går til internettet.
   - Kører RasPBX (Asterisk).

### Anvendt udstyr

| Enhed | Model / note |
|---|---|
| Fastnettelefon | Vilkårlig fastnettelefon med enten RJ11 eller telefonstik kabling |
| Telefonstik-adapter | Skal kun bruges hvis fastnettelefonen ikke har RJ11 stik fra start |
| ATA-modem | Behøves kun hvis man bruger fastnettelefon fremfor en IP-telefon |
| Raspberry Pi 3/4/5 | (RasPBX-installeret) |

---

## Asterisk (RasPBX)

Konfiguration af extensions, IVR, indgående routing og SIP-trunk

### Extension

Telefonen er extension 190 (`PJSIP/190`).

- `01`: hovedmenuen
- `07`: ring til TÅGEKAMMERET
- `08`: Forstyrrelsen
- 8 cifre eller +45 og 8 cifre: udgående opkald gennem fastnetudbyderen

Koderne ligger i `0x`-serien, som nummerplanen bruger til korte numre, så de kan ikke forveksles med et almindeligt 8-cifret nummer.

### IVR-menu

Menuprompten `main-menu` giver tre valg:

- 1: viderestiller til Jægerstuen (PJSIP/190); der lægges på, hvis ingen tager den inden 30 sekunder
- 2: Stregsystemet
- 3: Forstyrrelsen - `redirect-forstyrrelse`, derefter udgående opkald til Kresten og Amalie, og til sidst `forstyrrelse-ikke-kontaktbar`

Numrene til Forstyrrelsen står i `asterisk/etc/local-numbers.conf` (`[globals]`: `KRESTEN_MOBIL`, `AMALIE_MOBIL`). Filen er ignoreret af git og findes kun på Pi'en.

### Optagelser

Alle opkald optages med `MixMonitor` fra `[record]`, som hvert indgangspunkt i `from-sip` og `from-trunk` kalder. Filerne ligger i `/var/spool/asterisk/monitor` (8 kHz mono wav, ca. 1 MB pr. minut) og ryddes efter 30 dage:

```
sudo install -m 644 asterisk/tmpfiles-fastnet-recordings.conf /etc/tmpfiles.d/fastnet-recordings.conf
```

### Prompts

Optagelser med flere varianter ligger som én mappe per prompt, `custom/<prompt>/<variant>.wav`, og dialplanen vælger en tilfældig variant hver gang:

```
custom/main-menu/                  intro, 1-1..1-3, 2-1..2-10, 3-1..3-10, repeat-1..repeat-7
custom/redirect-forstyrrelse/      1..3
custom/stregsystem-velkommen/      1..7
custom/stregsystem-bruger/         1..6
custom/forstyrrelse-ikke-kontaktbar/  1
```

Hovedmenuen sættes sammen af en tilfældig intro og en tilfældig linje per valgmulighed, så `extensions.conf` spiller `${DIR}/intro&${DIR}/1-${RAND(1,3)}&...` i ét `Background()`. En ny optagelse kræver kun en fil mere i mappen og en hævet `RAND`-grænse; `sync.sh` linker hele mappen ind i `/var/lib/asterisk/sounds/custom/`. `asterisk/sounds/index.csv` siger, hvad hver fil indeholder. Kildeoptagelserne (44,1 kHz) og de splittede takes ligger i `audio/`, som er ignoreret af git.

### Stregsystem over telefonen

Menuvalg 2 spørger efter medlemsnummer (4 cifre) og slår medlemmet op i Stregsystemets API. Derefter indtastes produkt-ID og antal, og købet bogføres først efter et tryk på 1. Alle indtastninger afsluttes med firkant (#).

Købet går gennem `POST /api/sale`, så stregforbud, udsolgte varer og manglende medlemsgodkendelse afvises af Stregsystemet selv; telefonen siger "dit køb blev ikke bekræftet".

- AGI: `asterisk/agi-bin/stregsystem.py` (`check`, `sale`)
- API: `https://stregsystem.fklub.dk` og rum 10 (Jægerstuen), kan overskrives med `STREGSYSTEM_API` og `STREGSYSTEM_ROOM_ID` i Asterisks miljø
- Prompts i `/var/lib/asterisk/sounds/custom/`: `stregsystem-bruger-menu`, `stregsystem-product`, `stregsystem-amount`, `stregsystem-confirm`, `stregsystemet-purchase-ok`, `stregsystemet-purchase-failed` og den eksisterende `stregsystemet-member-no-exist`; dem med flere optagelser er mapper, se ovenfor

### Indgående opkald

- Indgående opkald fra udbyderen går til IVR-menuen (`[from-trunk]`); tavshed i menuen afslutter opkaldet

### SIP-trunk / fastnet-udbyder

- Privat fastnetudbyder (fx viptel.dk) konfigureres som primær SIP-trunk
- Asterisk sender opkald til udbyderen, som viderestiller til Danmarks mobilnet. Opkald fra mobilnettet modtages af udbyderen og sendes til Asterisk.

Kontoen hos udbyderen (registrering, brugernavn og adgangskode) står i `asterisk/etc/viptel.conf`, som er ignoreret af git; `sync.sh` linker den til `/etc/asterisk`. `pjsip.conf` har endpoint, aor og identify:

```
[viptel-trunk]
type=registration
outbound_auth=viptel-trunk-auth
server_uri=sip:registrar.viptel.dk
client_uri=sip:<nummer>@registrar.viptel.dk

[viptel-trunk-auth]
type=auth
username=<nummer>
password=<adgangskode>
```

---

## Arbejdsgang

1. Ret filerne i repoet
2. Commit og push
3. På Pi'en: `cd ~/fastnet && git pull && sudo ./sync.sh`
4. Genindlæs Asterisk: `./reload-dialplan.sh`

### ATA 190

Default login:
Admin mode: `admin:admin`
User mode: `cisco:cisco`

IVR voice prompt: `24726`


ATA190 kører CUCM, hvor SIP-felterne er readonly i admin panelet. Konfigurationen leveres derfor som en CUCM-profil over TFTP fra Raspberry Pi til ATA-modemmet.

- Profil: `ata190/ATA34DBFD18F2EC.cnf.xml` (port 1, extension 190, proxy 192.168.2.1)
- Dialplan: `ata190/fastnet-dialplan.xml` (peges på via `<dialTemplate>`); nummeret sendes 5 s efter sidste ciffer, eller straks når man afslutter med `#`
- TFTP-server: `ata190/tftpd.py` kører permanent som `fastnet-tftp.service` og udleverer `ata190/` ved hver opstart af modemmet. Installeres én gang:

```
sudo install -m 644 ata190/fastnet-tftp.service /etc/systemd/system/
sudo systemctl daemon-reload && sudo systemctl enable --now fastnet-tftp
sudo install -m 644 ata190/ata-dnsmasq.conf /etc/dnsmasq.d/ata.conf
sudo systemctl restart dnsmasq
```

- Efter factory reset eller ændret profil, kør på Pi'en: `sudo ./provision-ata190.sh [ata-ip]`

Modemmet henter sin profil over TFTP ved hver opstart, så serveren skal køre hele tiden - ellers kommer det op uden linje og uden klartone efter en afbrydelse. `provision-ata190.sh` tvinger et genstart ved at ændre TFTP-indstillingen i modemmet (et rent `/admin/reboot` gør intet), venter på at profil og dialplan bliver hentet i `/var/log/fastnet-tftp.log` og at 190 dukker op i `pjsip show contacts`. Modemmet registrerer sig uden password, da firmwaren ikke tager imod et SIP-password fra en unsigned TFTP-profil; derfor har endpointet `[190]` i `pjsip.conf` ingen `auth` og identificeres på extension plus fast IP.
