# TotemPlayer per iPhone: come metterla su TestFlight

L'app per iPhone **TotemPlayer** fa le stesse cose dell'app Android Lettore:

- trova da sola il Raspberry: indirizzo di casa, poi Tailscale (da fuori casa), poi la rete "Lettore" (10.42.0.1), poi cerca in tutta la rete Wi-Fi;
- se non lo trova, collega l'iPhone alla rete Wi-Fi **Lettore** (password `lettore` + PIN, ad esempio `lettore1234`): l'iPhone chiede conferma con "Accedi";
- ricorda più lettori (Ufficio, Fornitore…), con PIN e indirizzi;
- mostra la pagina del lettore e accede da sola con il PIN memorizzato;
- per caricare i video si sceglie da **Libreria foto**, **Scatta foto o registra video** oppure **Scegli file** (app File, iCloud Drive, chiavetta USB).

Sul Raspberry **non si cambia niente**: la pagina vede l'app iPhone come se fosse quella Android.

Il Mac non serve: l'app viene compilata da GitHub sui suoi computer Mac (GitHub Actions) e mandata direttamente su TestFlight.

---

## 1. Account Apple Developer (una volta sola)

1. Vai su <https://developer.apple.com/programs/enroll/> e iscriviti all'**Apple Developer Program** con il tuo ID Apple (99 € l'anno). L'attivazione può richiedere da qualche ora a un paio di giorni.
2. Quando è attivo, apri <https://developer.apple.com/account> → **Membership details** (Dettagli abbonamento) e copia il **Team ID** (10 caratteri, tipo `AB12CD34EF`).

## 2. Identificativo dell'app (Bundle ID)

1. Apri <https://developer.apple.com/account/resources/identifiers/list> → tasto **+**.
2. Scegli **App IDs** → **App** → Continua.
3. Descrizione: `TotemPlayer`. Bundle ID: **Explicit** → `it.totemplayer.app`.
   - Se Apple dice che è già usato, scegline un altro tuo, ad esempio `it.tuonome.totemplayer`, e segnalo (serve al punto 5).
4. Nell'elenco **Capabilities** metti la spunta su **Hotspot** (serve per collegarsi da sola alla rete Wi-Fi "Lettore").
5. Continua → Registra.

## 3. L'app su App Store Connect

1. Apri <https://appstoreconnect.apple.com> → **App** → tasto **+** → **Nuova app**.
2. Piattaforma **iOS**, nome `TotemPlayer` (se è già preso da altri, ad esempio `TotemPlayer Video`), lingua **Italiano**, Bundle ID quello del punto 2, SKU `totemplayer-ios`, accesso completo.
3. Crea. Non serve compilare altro per TestFlight interno.

## 4. Chiave API (permette a GitHub di firmare e caricare l'app)

1. In App Store Connect: **Utenti e accessi** → scheda **Integrazioni** → **App Store Connect API** → **Chiavi del team**.
   (La prima volta bisogna accettare le condizioni e premere "Richiedi accesso": è immediato.)
2. Tasto **+** (Genera chiave API): nome `GitHub`, accesso **Admin**.
   L'accesso Admin serve perché GitHub deve poter creare da solo il certificato e il profilo di firma.
3. Scarica il file `AuthKey_XXXXXXXXXX.p8`. **Si può scaricare una volta sola**: tienilo al sicuro e non mandarlo a nessuno.
4. Copia anche:
   - **ID chiave** (Key ID, 10 caratteri, è anche nel nome del file);
   - **ID emittente** (Issuer ID, in alto nella pagina, tipo `69a6de7f-...`).

> **Configurazione attuale (dicembre 2026):** la firma è **manuale**, come per le altre app del team.
> Su GitHub ci sono 7 secret: `APPLE_TEAM_ID`, `ASC_KEY_ID`, `ASC_ISSUER_ID`, `ASC_KEY_P8` (chiave API "Ghithub Testflight", ruolo Gestore dell'app),
> `IOS_DISTRIBUTION_P12`, `IOS_DISTRIBUTION_P12_PASSWORD` (certificato Apple Distribution, cartella `Documents\AttualoFirma`)
> e `IOS_APPSTORE_PROFILE` (profilo "TotemPlayer App Store", scade il 23/11/2027 insieme al certificato).
> Il certificato si ricarica con `carica-certificato.ps1`.

## 5. I secret su GitHub (li inserisci tu, nessuno li vede)

Apri il repository su GitHub → **Settings** → **Secrets and variables** → **Actions** → **New repository secret** e crea questi quattro:

| Nome | Cosa ci metti |
|---|---|
| `APPLE_TEAM_ID` | il Team ID del punto 1 |
| `ASC_KEY_ID` | l'ID chiave del punto 4 |
| `ASC_ISSUER_ID` | l'ID emittente del punto 4 |
| `ASC_KEY_P8` | tutto il contenuto del file `.p8` (aprilo con Blocco note e copia tutto, comprese le righe `-----BEGIN PRIVATE KEY-----` e `-----END PRIVATE KEY-----`) |

Se al punto 2 hai usato un Bundle ID diverso da `it.totemplayer.app`: nella stessa pagina apri la scheda **Variables** → **New repository variable**, nome `BUNDLE_ID`, valore il tuo Bundle ID.

In alternativa puoi farlo dal terminale di Windows (PowerShell), dentro la cartella `app-ios`; ogni comando chiede di incollare il valore:

```powershell
gh secret set APPLE_TEAM_ID
gh secret set ASC_KEY_ID
gh secret set ASC_ISSUER_ID
Get-Content "C:\percorso\AuthKey_XXXXXXXXXX.p8" -Raw | gh secret set ASC_KEY_P8
```

## 6. Compilare e caricare su TestFlight

1. Su GitHub apri il repository → **Actions** → a sinistra **TestFlight** → **Run workflow** → versione `1.0` → **Run workflow**.
2. Ci vogliono circa 10-15 minuti. Se finisce con la spunta verde, l'app è stata caricata.
3. Dopo altri 10-30 minuti Apple finisce di elaborarla e compare in App Store Connect → la tua app → **TestFlight**.
4. Per ogni nuova versione basta ripetere "Run workflow" (il numero di build sale da solo).

C'è anche il controllo **Compila**: parte da solo a ogni modifica e verifica soltanto che l'app si compili, senza account Apple.

## 7. Installarla sull'iPhone

1. App Store Connect → la tua app → **TestFlight** → **Test interni** → tasto **+** per creare un gruppo (es. `Io`) → aggiungi te stesso (e chi vuoi del tuo team).
   La prima volta Apple può chiedere informazioni sulla crittografia: l'app è già impostata come "nessuna crittografia speciale", quindi di solito non chiede nulla.
2. Sull'iPhone installa l'app **TestFlight** dall'App Store, poi apri l'invito arrivato per email e tocca **Installa**.
3. Al primo avvio di TotemPlayer:
   - quando chiede **"TotemPlayer vuole trovare dispositivi sulla rete locale"** tocca **Consenti** (senza questo non trova il Raspberry in casa);
   - quando deve usare la rete del Raspberry chiede **"Vuoi accedere alla rete Wi-Fi Lettore?"**: tocca **Accedi**.

Per far provare l'app a persone fuori dal tuo team (test esterni) Apple fa prima un breve controllo della build (circa un giorno).

---

## Differenze rispetto ad Android

- Non c'è il tasto Indietro: per tornare all'elenco usa **I miei lettori** nella pagina, oppure scorri dal bordo sinistro.
- Nell'elenco dei lettori, **tieni premuto** su un lettore per cambiare il PIN o toglierlo.
- Trascina in giù la pagina per ricaricarla.
- Mentre carichi un video **tieni l'app aperta**: se passi a un'altra app, iOS ferma il caricamento dopo poco.
- Se un video scelto da **Libreria foto** arriva più leggero o di qualità più bassa, sceglilo da **Scegli file** (prima salvalo in File con "Condividi → Salva su File").

## Se qualcosa non va

- **"Manca un secret"**: controlla i quattro nomi del punto 5, scritti esattamente così.
- **Errore su Bundle ID o profilo di firma**: controlla che il Bundle ID del punto 2 sia uguale a quello dell'app del punto 3 (e alla variabile `BUNDLE_ID`, se l'hai usata) e che la chiave sia **Admin**.
- **Errore sul numero massimo di certificati**: su <https://developer.apple.com/account/resources/certificates/list> revoca i certificati vecchi creati da GitHub e rilancia.
- **Non trova il Raspberry in casa**: Impostazioni dell'iPhone → **Privacy e sicurezza** → **Rete locale** → attiva **TotemPlayer**.

## Dove sono i file

- `Lettore/` — il codice dell'app (Swift):
  - `Rete.swift` — ricerca del lettore, rete "Lettore", indirizzi;
  - `Modello.swift` — elenco dei lettori, PIN, ordine di ricerca (come `MainActivity.java`);
  - `Web.swift` — la pagina del lettore e il ponte `Android.*` (getPin, savePin, setInfo, setRemote, showDevices, changeServer, wifiChanging);
  - `Schermate.swift` — le schermate dell'app;
  - `Info.plist`, `Lettore.entitlements` — permessi (rete locale, Foto, fotocamera, Wi-Fi Hotspot).
- `project.yml` — descrizione del progetto Xcode (lo crea XcodeGen durante la compilazione).
- `.github/workflows/compila.yml` e `testflight.yml` — la compilazione su GitHub.
