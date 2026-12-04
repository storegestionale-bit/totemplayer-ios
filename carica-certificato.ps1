# Carica su GitHub il certificato di distribuzione Apple (dalla cartella AttualoFirma) per TotemPlayer.
# I valori passano direttamente da questo PC a GitHub: non vengono mostrati.
$d = 'C:\Users\resto\Documents\AttualoFirma'
$r = 'storegestionale-bit/totemplayer-ios'
$ok = $true

foreach ($p in @(@('IOS_DISTRIBUTION_P12', 'p12-base64.txt'), @('IOS_DISTRIBUTION_P12_PASSWORD', 'p12-password.txt'))) {
    $file = Join-Path $d $p[1]
    if (-not (Test-Path $file)) { Write-Host "Manca il file $file" -ForegroundColor Red; $ok = $false; continue }
    $valore = (Get-Content $file -Raw).Trim()
    $valore | gh secret set $p[0] -R $r
    if ($LASTEXITCODE -ne 0) { Write-Host "Errore nel caricare $($p[0])" -ForegroundColor Red; $ok = $false }
}

Write-Host ''
if ($ok) { Write-Host 'Fatto! Ora scrivi "fatto" a Claude.' -ForegroundColor Green }
else { Write-Host 'Qualcosa non ha funzionato: copia il messaggio rosso e mandalo a Claude.' -ForegroundColor Yellow }
gh secret list -R $r
