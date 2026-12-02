# Compila Schedario per Android: prima la libreria Rust con il compilatore
# dell'NDK (versione ottimizzata), poi l'app con Gradle (GameActivity e la
# parte Java).
#   .\compila.ps1                  versione di sviluppo:
#                                  progetto\app\build\outputs\apk\debug\app-debug.apk,
#                                  firmata con la chiave di sviluppo standard di Android
#   .\compila.ps1 -Pubblicazione   versione da pubblicare: il pacchetto per il
#                                  Play Store (bundle\release\app-release.aab) e l'APK
#                                  da distribuire altrove (apk\release\app-release.apk).
#                                  Servono schedarioId e il file della firma, vedi
#                                  progetto\app\build.gradle.
# Niente 'Stop': cargo e Gradle scrivono i progressi su stderr. Gli errori si
# controllano con $LASTEXITCODE.
param([switch]$Pubblicazione)
$ErrorActionPreference = 'Continue'

# AppData\Local chiesta a Windows: in qualche terminale (per esempio quello
# dell'app di Claude) la variabile LOCALAPPDATA non c'e'.
$locale = [Environment]::GetFolderPath('LocalApplicationData')
$env:JAVA_HOME = "$locale\Programs\jdk-21"
# SDK e NDK in %USERPROFILE%\Android\Sdk, cartella vera. Non in AppData:
# installato dal terminale dell'app di Claude (pacchetto MSIX) finiva nella
# cartella privata dell'app, che il resto di Windows (anche la scheda
# Terminale) non vede. La vecchia posizione resta come riserva.
$profilo = [Environment]::GetFolderPath('UserProfile')
$env:ANDROID_HOME = if (Test-Path "$profilo\Android\Sdk\ndk\28.2.13676358") { "$profilo\Android\Sdk" } else { "$locale\Android\Sdk" }
$env:ANDROID_SDK_ROOT = $env:ANDROID_HOME
$ndk = "$env:ANDROID_HOME\ndk\28.2.13676358"
$env:ANDROID_NDK_ROOT = $ndk
$bin = "$ndk\toolchains\llvm\prebuilt\windows-x86_64\bin"
$env:CARGO_TARGET_AARCH64_LINUX_ANDROID_LINKER = "$bin\aarch64-linux-android26-clang.cmd"
$env:CC_aarch64_linux_android = "$bin\aarch64-linux-android26-clang.cmd"
$env:CXX_aarch64_linux_android = "$bin\aarch64-linux-android26-clang++.cmd"
$env:AR_aarch64_linux_android = "$bin\llvm-ar.exe"
$env:PATH = "$env:USERPROFILE\.cargo\bin;$env:JAVA_HOME\bin;$env:PATH"
$gradle = "$locale\Programs\gradle-8.14.3\bin\gradle.bat"

$radice = Split-Path $PSScriptRoot -Parent
# Percorso dell'SDK anche nel file che Gradle legge per primo: non dipende
# dalle variabili d'ambiente che arrivano (o no) al processo di Gradle.
# local.properties non va nel repository (.gitignore).
[IO.File]::WriteAllText("$PSScriptRoot\progetto\local.properties",
    "sdk.dir=" + ($env:ANDROID_HOME -replace '\\', '\\' -replace ':', '\:') + "`n", (New-Object System.Text.UTF8Encoding($false)))
Push-Location $radice
try {
    cargo build --release --target aarch64-linux-android -p schedario-android
    if ($LASTEXITCODE -ne 0) { throw "Compilazione Rust non riuscita" }

    $librerie = "$PSScriptRoot\progetto\app\src\main\jniLibs\arm64-v8a"
    New-Item -ItemType Directory -Force $librerie | Out-Null
    Copy-Item "$radice\target\aarch64-linux-android\release\libschedario_android.so" $librerie -Force

    $uscite = "$PSScriptRoot\progetto\app\build\outputs"
    if ($Pubblicazione) {
        # La password della chiave non e' salvata da nessuna parte: si chiede
        # qui e passa a Gradle solo per questa compilazione (vedi build.gradle).
        $fileFirma = if ($env:SCHEDARIO_FIRMA) { $env:SCHEDARIO_FIRMA } else { "$env:USERPROFILE\.schedario\firma.properties" }
        if ((Test-Path $fileFirma) -and -not $env:SCHEDARIO_FIRMA_PASSWORD) {
            $segreta = Read-Host -AsSecureString "Password della chiave di firma"
            $env:SCHEDARIO_FIRMA_PASSWORD = [Runtime.InteropServices.Marshal]::PtrToStringBSTR([Runtime.InteropServices.Marshal]::SecureStringToBSTR($segreta))
            $passwordChiesta = $true
        }
        try {
            & $gradle -p "$PSScriptRoot\progetto" bundleRelease assembleRelease --console=plain
        } finally {
            if ($passwordChiesta) { Remove-Item Env:\SCHEDARIO_FIRMA_PASSWORD -ErrorAction SilentlyContinue }
        }
        if ($LASTEXITCODE -ne 0) { throw "Gradle non riuscito" }
        $risultati = @("$uscite\bundle\release\app-release.aab", "$uscite\apk\release\app-release*.apk")
        # L'APK firmato, con il nome da allegare alla Release di GitHub.
        $firmato = "$uscite\apk\release\app-release.apk"
        if (Test-Path $firmato) {
            $versione = (Select-String -Path "$radice\Cargo.toml" -Pattern '^version\s*=\s*"(.+)"' | Select-Object -First 1).Matches[0].Groups[1].Value
            New-Item -ItemType Directory -Force "$radice\dist" | Out-Null
            Copy-Item $firmato "$radice\dist\Schedario-v$versione.apk" -Force
            $risultati += "$radice\dist\Schedario-v$versione.apk"
        }
    } else {
        & $gradle -p "$PSScriptRoot\progetto" assembleDebug --console=plain
        if ($LASTEXITCODE -ne 0) { throw "Gradle non riuscito" }
        $risultati = "$uscite\apk\debug\app-debug.apk"
    }
    Get-Item $risultati | Select-Object FullName, @{ n = 'MB'; e = { [math]::Round($_.Length / 1MB, 1) } }
}
finally {
    Pop-Location
}
