$ErrorActionPreference = 'Stop'
Push-Location "$PSScriptRoot/../apps/core"
try {
    if (!(Test-Path windows)) {
        flutter create --platforms=windows --project-name=core --org=dev.khonager --no-pub build/runner
        if ($LASTEXITCODE) { throw 'Failed to generate Windows runner' }
        Copy-Item build/runner/windows . -Recurse
        foreach ($file in 'windows/runner/main.cpp','windows/runner/Runner.rc') {
            (Get-Content $file -Raw).Replace('"core"', '"Core"') | Set-Content $file -Encoding utf8
        }
    }
    Copy-Item "$PSScriptRoot/core.ico" windows/runner/resources/app_icon.ico -Force
    flutter pub get
    if ($LASTEXITCODE) { throw 'Could not resolve dependencies' }
} finally {
    Pop-Location
}
