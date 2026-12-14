# Prove end-to-end

Percorsi [Maestro](https://docs.maestro.dev) eseguiti sull'app vera, in versione release,
contro un server finto locale. Non toccano mai il database reale.

| Percorso | Cosa verifica |
|---|---|
| `capture` | Seme con due pensieri, catturato sopra un'altra app |
| `offline_retry` | Senza rete il testo sopravvive alla chiusura forzata; il reinvio crea un solo seme |
| `bubble` | Accensione della bolla, cattura, spegnimento sulla X |

## Uso

```powershell
node e2e/run.mjs                  # tutti i percorsi
node e2e/run.mjs capture          # solo uno
node e2e/run.mjs --build bubble   # ricompila prima l'APK
```

`--stop` chiude l'emulatore alla fine, `--repeat N` ripete, `--setup` ricrea lo stato salvato
(serve la prima volta su un PC nuovo).

Servono Java 17+, l'immagine Android 35 Google Play e, se non sono nel PATH:
`E2E_MAESTRO` (file `maestro` o `maestro.bat`) ed `E2E_FLUTTER` (Flutter 3.27.1, come nella CI).

Se un percorso fallisce, il comando stampa il passo e i testi che erano a video.
Schermate e log restano in `build/e2e`: aprirli solo se il testo non basta.

## Quando usarli

- Una volta per consegna, e solo i percorsi della parte modificata.
- Mai durante lo sviluppo: lì bastano i test collegati ai file modificati,
  `node scripts/affected_tests.mjs`.
- Nuovi percorsi solo per ciò che i test Dart non vedono: finestre di sistema, tastiera,
  altre app, chiusura del processo.

## Scrivere un percorso

Cercare gli elementi per testo, non per coordinate (unica eccezione: trascinamenti e icone
senza etichetta). Non inserire pause: `assertVisible` aspetta da solo. `hideKeyboard` equivale
a Indietro e può chiudere la schermata. `steps/backend.js` controlla cosa è arrivato al server.
