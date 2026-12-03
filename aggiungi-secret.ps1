# Inserisce i 4 secret di TotemPlayer su GitHub, uno alla volta.
# I valori li scrivi/incolli tu: vanno direttamente a GitHub e non vengono salvati da nessuna parte.
$ErrorActionPreference = 'Stop'
$repo = 'storegestionale-bit/totemplayer-ios'

function Invia-Secret($nome, $valore) {
    gh secret set $nome -R $repo --body $valore
    if ($LASTEXITCODE -ne 0) { throw "Non sono riuscito a salvare $nome" }
    Write-Host "  OK: $nome salvato" -ForegroundColor Green
}

function Chiedi($testo) {
    while ($true) {
        $v = (Read-Host $testo).Trim()
        if ($v) { return $v }
        Write-Host '  Non hai scritto niente, riprova.' -ForegroundColor Yellow
    }
}

Write-Host ''
Write-Host '=== Secret di TotemPlayer per GitHub ===' -ForegroundColor Cyan
Write-Host 'Incolla con il tasto destro del mouse, poi premi Invio.'
Write-Host ''

Write-Host '1/4  Team ID: lo trovi su developer.apple.com/account > Membership details (10 caratteri, es. AB12CD34EF)'
Invia-Secret 'APPLE_TEAM_ID' (Chiedi 'Team ID')
Write-Host ''

Write-Host '2/4  ID chiave (Key ID): App Store Connect > Utenti e accessi > Integrazioni > App Store Connect API (10 caratteri)'
Invia-Secret 'ASC_KEY_ID' (Chiedi 'ID chiave')
Write-Host ''

Write-Host '3/4  ID emittente (Issuer ID): nella stessa pagina, in alto (es. 69a6de7f-....)'
Invia-Secret 'ASC_ISSUER_ID' (Chiedi 'ID emittente')
Write-Host ''

Write-Host '4/4  File della chiave AuthKey_XXXXXXXXXX.p8: si apre una finestra per sceglierlo.'
Add-Type -AssemblyName System.Windows.Forms
$dlg = New-Object System.Windows.Forms.OpenFileDialog
$dlg.Title = 'Scegli il file AuthKey_....p8'
$dlg.Filter = 'Chiave App Store Connect (*.p8)|*.p8|Tutti i file|*.*'
$dlg.InitialDirectory = [Environment]::GetFolderPath('UserProfile') + '\Downloads'
if ($dlg.ShowDialog() -ne [System.Windows.Forms.DialogResult]::OK) { throw 'Nessun file scelto' }
$p8 = Get-Content -Raw -Path $dlg.FileName
if ($p8 -notmatch 'BEGIN PRIVATE KEY') { throw 'Questo file non sembra una chiave .p8 di Apple' }
Invia-Secret 'ASC_KEY_P8' $p8

Write-Host ''
Write-Host 'Fatto! Secret presenti su GitHub:' -ForegroundColor Cyan
gh secret list -R $repo
Write-Host ''
Write-Host 'Ora puoi chiudere questa scheda.'
