# Compone la descrizione della Release di GitHub di una versione: la sezione
# "## <versione>" di NOVITA.md dentro il modello .github/modello-release.md.
# La usano il flusso .github/workflows/rilascio.yml (su Linux, con pwsh) e
# script\pubblica.ps1 (sul PC). Il file resta ASCII: PowerShell 5.1 legge gli
# script senza BOM come ANSI; i testi con accenti stanno nei file .md.
#
#   .\script\note-release.ps1                    versione di Cargo.toml, a schermo
#   .\script\note-release.ps1 -Versione 1.0.1 -Uscita note.md
param(
    [string]$Versione,
    [string]$Uscita
)
$ErrorActionPreference = 'Stop'
$radice = Split-Path -Parent $PSScriptRoot
$utf8 = New-Object System.Text.UTF8Encoding($false)

if (-not $Versione) {
    $cargo = [IO.File]::ReadAllText((Join-Path $radice 'Cargo.toml'), $utf8)
    $Versione = [regex]::Match($cargo, '(?m)^version\s*=\s*"([^"]+)"').Groups[1].Value
}
$Versione = $Versione.TrimStart('v')

# La sezione della versione: dalla riga "## 1.2.3" (con o senza data dopo)
# fino alla sezione seguente.
$righe = [IO.File]::ReadAllText((Join-Path $radice 'NOVITA.md'), $utf8) -split "`r?`n"
$dentro = $false
$sezione = New-Object System.Collections.Generic.List[string]
foreach ($riga in $righe) {
    if ($riga -match '^##\s+v?(\S+)') {
        if ($dentro) { break }
        $dentro = ($Matches[1] -eq $Versione)
        continue
    }
    if ($dentro) { $sezione.Add($riga) }
}
$novita = ($sezione -join "`n").Trim()
if (-not $novita) {
    throw "NOVITA.md non ha la sezione '## $Versione': scrivere le novita' prima di pubblicare."
}

$modello = [IO.File]::ReadAllText((Join-Path $radice '.github/modello-release.md'), $utf8)
$testo = $modello.Replace('{novita}', $novita).Replace('{versione}', $Versione).Replace("`r`n", "`n")
if ($Uscita) {
    [IO.File]::WriteAllText($Uscita, $testo, $utf8)
} else {
    $testo
}
