# Pubblica una nuova versione di Schedario su GitHub, con un solo comando.
#
#   powershell -NoProfile -ExecutionPolicy Bypass -File .\script\pubblica.ps1
#   ... -Bozza      per lasciare la Release in bozza invece di pubblicarla
#
# Prima: alzare la versione in Cargo.toml (e android\Cargo.toml) e scrivere la
# sua sezione "## x.y.z" in NOVITA.md, poi fare il commit. Lo script:
#  1. controlla versione, novita', che tutto sia nel commit e inviato;
#  2. crea e invia l'etichetta vX.Y.Z: GitHub compila i programmi per
#     computer (.github/workflows/rilascio.yml);
#  3. compila e firma l'APK (android\compila.ps1 -Pubblicazione: chiede la
#     password della chiave);
#  4. crea o aggiorna la Release con la descrizione (script\note-release.ps1)
#     e le allega l'APK;
#  5. aspetta la fine della compilazione su GitHub e, se ci sono tutti i file,
#     pubblica; altrimenti lascia la bozza e dice cosa manca.
# Serve gh (GitHub CLI) collegato all'account: gh auth login (una volta).
# Il file resta ASCII: PowerShell 5.1 legge gli script senza BOM come ANSI.
param([switch]$Bozza)

$ErrorActionPreference = 'Stop'
$radice = Split-Path -Parent $PSScriptRoot
Set-Location $radice
$utf8 = New-Object System.Text.UTF8Encoding($false)

function Find-Programma($nome, $predefinito) {
    $c = Get-Command $nome -ErrorAction SilentlyContinue
    if ($c) { return $c.Source }
    if (Test-Path $predefinito) { return $predefinito }
    throw "Programma non trovato: $nome"
}
$git = Find-Programma 'git' 'C:\Program Files\Git\cmd\git.exe'
$gh = Find-Programma 'gh' 'C:\Program Files\GitHub CLI\gh.exe'
function Invoke-Git { & $git @args; if ($LASTEXITCODE -ne 0) { throw "git $($args -join ' ') non riuscito" } }

# 1. Versione, novita', stato del repository e accesso a GitHub.
$cargo = [IO.File]::ReadAllText("$radice\Cargo.toml", $utf8)
$versione = [regex]::Match($cargo, '(?m)^version\s*=\s*"([^"]+)"').Groups[1].Value
$etichetta = "v$versione"
Write-Host "== Schedario $versione ($etichetta)"
$note = Join-Path ([IO.Path]::GetTempPath()) "schedario-note-$versione.md"
& "$PSScriptRoot\note-release.ps1" -Versione $versione -Uscita $note

& $gh auth status *> $null
if ($LASTEXITCODE -ne 0) { throw "gh non e' collegato a GitHub: eseguire una volta  gh auth login" }

$sporco = & $git status --porcelain
if ($sporco) { throw "Ci sono modifiche non nel commit:`n$($sporco -join "`n")`nFare prima il commit." }
Invoke-Git push --quiet origin HEAD

# 2. Etichetta: se manca si crea; in ogni caso si invia (fa partire GitHub).
& $git rev-parse -q --verify "refs/tags/$etichetta" *> $null
if ($LASTEXITCODE -ne 0) {
    Invoke-Git tag -a $etichetta -m "Schedario $versione"
    Write-Host "Etichetta $etichetta creata."
}
Invoke-Git push --quiet origin $etichetta
$inizio = Get-Date

# 3. APK firmato (chiede la password).
Write-Host "== APK firmato"
& powershell -NoProfile -ExecutionPolicy Bypass -File "$radice\android\compila.ps1" -Pubblicazione
if ($LASTEXITCODE -ne 0) { throw "Compilazione dell'APK non riuscita" }
$apk = "$radice\dist\Schedario-v$versione.apk"
if (-not (Test-Path $apk) -or (Get-Item $apk).LastWriteTime -lt $inizio) { throw "APK nuovo non trovato: $apk" }

# 4. Release: creata qui (se GitHub non l'ha ancora fatto) o aggiornata.
Write-Host "== Release su GitHub"
& $gh release view $etichetta *> $null
if ($LASTEXITCODE -ne 0) {
    & $gh release create $etichetta --draft --title "Schedario $etichetta" --notes-file $note
} else {
    & $gh release edit $etichetta --title "Schedario $etichetta" --notes-file $note
}
if ($LASTEXITCODE -ne 0) { throw "Creazione o aggiornamento della Release non riuscito" }
& $gh release upload $etichetta $apk --clobber
if ($LASTEXITCODE -ne 0) { throw "Caricamento dell'APK non riuscito" }
Write-Host "APK caricato."

# 5. Attesa della compilazione su GitHub, poi pubblicazione.
Write-Host "== Compilazione su GitHub (Windows, Linux, macOS)"
$id = $null
for ($i = 0; $i -lt 20 -and -not $id; $i++) {
    $id = & $gh run list --workflow rilascio.yml --branch $etichetta --limit 1 --json databaseId --jq '.[0].databaseId'
    if (-not $id) { Start-Sleep 15 }
}
if ($id) {
    & $gh run watch $id --interval 30
} else {
    Write-Host "ATTENZIONE: compilazione su GitHub non trovata."
}

$attesi = @("Schedario-v$versione-windows-x64.zip", "Schedario-v$versione-linux-x64.tar.gz",
    "Schedario-v$versione-macos-arm64.zip", "Schedario-v$versione.apk", 'SHA256SUMS.txt')
$presenti = & $gh release view $etichetta --json assets --jq '.assets[].name'
$mancano = $attesi | Where-Object { $presenti -notcontains $_ }
if ($mancano) {
    Write-Host "La Release resta in BOZZA. Mancano: $($mancano -join ', ')"
    Write-Host "Per aggiungerli: pagina Actions su GitHub, esecuzione 'Rilascio' di $etichetta, Re-run failed jobs; poi rieseguire questo script."
    exit 1
}
if ($Bozza) {
    Write-Host "Tutto pronto. La Release resta in bozza (-Bozza): pubblicarla da GitHub."
} else {
    & $gh release edit $etichetta --draft=false --latest
    if ($LASTEXITCODE -ne 0) { throw "Pubblicazione non riuscita" }
    Write-Host "Pubblicata: https://github.com/Allosso/Schedario/releases/tag/$etichetta"
}
