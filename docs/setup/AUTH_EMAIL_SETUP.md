# Email di accesso: configurazione

L'app conferma registrazione, reset password e cambio email con un **codice**
scritto nell'app. Questa guida copre ciò che si imposta fuori dal codice.
Test e produzione usano lo stesso progetto Supabase: ogni passo vale subito per tutti.

Nessuna password va scritta nel repository, che è pubblico.

## 1. Mittente Gmail
1. Crea un account Gmail dedicato all'app (non quello personale).
2. Attiva la verifica in due passaggi: <https://myaccount.google.com/security>.
3. Crea una "password per le app": <https://myaccount.google.com/apppasswords>.
   Sono 16 lettere: servono al passo 2 e non vengono più mostrate.

## 2. SMTP in Supabase
Authentication → Emails → SMTP Settings → *Enable custom SMTP*:

| Campo | Valore |
|---|---|
| Sender email | l'indirizzo Gmail dedicato |
| Sender name | Solducci |
| Host | `smtp.gmail.com` |
| Port | `465` |
| Username | l'indirizzo Gmail dedicato |
| Password | la password per le app, senza spazi |

Poi in Authentication → Rate Limits controlla le email all'ora: 30 bastano per iniziare.

## 3. Pagina di appoggio
1. Su GitHub: Settings → Pages → Source: **GitHub Actions**.
2. Quando `site/` è in `main`, il workflow *Deploy site* la pubblica. Se è partito
   prima del punto 1, rilancialo a mano da Actions.
3. Controlla che si apra <https://gokugunz.github.io/solducci/>.

## 4. Indirizzi in Supabase
Authentication → URL Configuration:
- **Site URL**: `https://gokugunz.github.io/solducci/`
- **Redirect URLs**: nessuno. Se c'è `localhost`, toglilo.

## 5. Impostazioni del provider Email
Authentication → Sign In / Providers → Email:
- *Confirm email*: attivo. Gli inviti ai gruppi si fidano dell'indirizzo confermato.
- *Secure email change*: attivo. L'app chiede un codice al vecchio e uno al nuovo indirizzo.
- *Email OTP length*: 6 (l'app accetta da 6 a 10 cifre).
- *Email OTP expiration*: 3600 secondi o meno.

## 6. Testi delle email
Authentication → Emails → Templates. Incolla il contenuto dei file:

| Modello | Oggetto | File | Quando |
|---|---|---|---|
| Confirm sign up | Il tuo codice Solducci | `supabase/templates/confirm_signup.html` | subito |
| Reset password | Codice per la nuova password | `supabase/templates/reset_password.html` | con il rilascio dell'app |
| Change email address | Conferma il cambio email | `supabase/templates/change_email.html` | con il rilascio dell'app |

Non aggiungere link al modello del reset: link e codice sono lo stesso token, e un
antivirus che apre il link rende inutile il codice.

Il modello della registrazione tiene anche il link per chi ha una versione vecchia
dell'app. Quando tutti hanno aggiornato, togli quel paragrafo.

## 7. Prova
Con un indirizzo **che non è nel team Supabase**:
1. registrati, scrivi il codice, entra;
2. cancella i dati dell'app dalle impostazioni di Android (l'app non ha un pulsante
   per uscire), usa "Password dimenticata?" e scegli una nuova password;
3. controlla che le email non finiscano nello spam.

Se le email non arrivano: Supabase → Logs → Auth.

## 8. Eliminazione account
Funziona dopo la migrazione `20261227_account_management.sql`; prima, l'app risponde
"Funzione non ancora disponibile". Se al database mancano i permessi necessari la
migrazione si ferma senza cambiare nulla. Per saperlo prima, in Supabase → SQL Editor
(sola lettura, devono essere tutti `true`):

```sql
SELECT has_table_privilege('postgres', 'auth.users', 'UPDATE') AS users,
       has_table_privilege('postgres', 'auth.identities', 'DELETE') AS identities,
       has_table_privilege('postgres', 'auth.sessions', 'DELETE') AS sessions,
       has_table_privilege('postgres', 'auth.mfa_factors', 'DELETE') AS mfa,
       has_table_privilege('postgres', 'auth.one_time_tokens', 'DELETE') AS tokens;
```

Provala con un account creato apposta: non si può annullare.

## Limiti
Gmail personale invia circa 500 email al giorno e non è pensato per un'app che cresce.
Con un dominio proprio basta cambiare i dati del passo 2.
