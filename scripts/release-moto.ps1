param(
    [string]$CommitMessage = "",
    [string]$RepositoryRoot = "E:\workspace\javaspace\moto",
    [string]$Maven = "D:\Maven\apache-maven-3.9.9\bin\mvn.cmd",
    [string]$Image = "laoliusf911/moto-app",
    [string]$ContainerName = "moto-app",
    [string]$HostPort = "12813",
    [string]$ContainerPort = "18080",
    [string]$DbMount = "D:\Docker\moto\moto.db:/app/moto.db",
    [string]$OcrBaseUrl = "http://host.docker.internal:1224"
)

$ErrorActionPreference = "Stop"

function Invoke-Checked {
    param(
        [string]$FilePath,
        [string[]]$Arguments,
        [string]$WorkingDirectory = $RepositoryRoot
    )

    & $FilePath @Arguments
    if ($LASTEXITCODE -ne 0) {
        throw "Command failed: $FilePath $($Arguments -join ' ')"
    }
}

function Should-ExcludeFromGit {
    param([string]$Path)

    $normalized = $Path -replace "\\", "/"
    return $normalized -eq "backend/moto.db" `
        -or $normalized -eq "moto.db" `
        -or $normalized -eq "moto.db.bak" `
        -or $normalized -like "*.db" `
        -or $normalized -like "*.db.bak" `
        -or $normalized -like ".idea/*" `
        -or $normalized -like "*.log"
}

Set-Location $RepositoryRoot

$branch = (& git branch --show-current).Trim()
if ($branch -ne "main") {
    throw "Expected branch main, current branch is $branch"
}

$statusLines = & git status --porcelain
$pathsToStage = @()
foreach ($line in $statusLines) {
    if ($line.Length -lt 4) {
        continue
    }

    $path = $line.Substring(3).Trim()
    if ($path -match " -> ") {
        $path = ($path -split " -> ")[-1].Trim()
    }

    if (-not (Should-ExcludeFromGit $path)) {
        $pathsToStage += $path
    }
}

if ($pathsToStage.Count -gt 0) {
    Invoke-Checked git (@("-C", $RepositoryRoot, "add") + $pathsToStage)
    if ([string]::IsNullOrWhiteSpace($CommitMessage)) {
        $CommitMessage = "Release moto app"
    }
    Invoke-Checked git @("-C", $RepositoryRoot, "commit", "-m", $CommitMessage)
} else {
    Write-Host "No code or documentation changes to commit."
}

Invoke-Checked git @("-C", $RepositoryRoot, "push", "origin", "main")
$shortHash = (& git -C $RepositoryRoot rev-parse --short HEAD).Trim()

Invoke-Checked $Maven @("-q", "-DskipTests", "package") "$RepositoryRoot\backend"

$buildDir = "D:\Docker\moto-build"
New-Item -ItemType Directory -Force -Path $buildDir | Out-Null
Copy-Item "$RepositoryRoot\backend\target\moto-app-0.0.1-SNAPSHOT.jar" "$buildDir\moto-app-0.0.1-SNAPSHOT.jar" -Force
Copy-Item "$RepositoryRoot\backend\src\main\resources\schema.sql" "$buildDir\schema.sql" -Force
Copy-Item "$RepositoryRoot\backend\moto.db" "$buildDir\moto.db" -Force

Invoke-Checked docker @("build", "-t", "$Image`:latest", "-t", "$Image`:$shortHash", $buildDir)
Invoke-Checked docker @("push", "$Image`:latest")
Invoke-Checked docker @("push", "$Image`:$shortHash")

$existingContainer = (& docker ps -a --format "{{.Names}}" | Where-Object { $_ -eq $ContainerName })
if ($existingContainer) {
    Invoke-Checked docker @("rm", "-f", $ContainerName)
}

Invoke-Checked docker @(
    "run", "-d",
    "--name", $ContainerName,
    "--restart", "unless-stopped",
    "-p", "$HostPort`:$ContainerPort",
    "-e", "APP_OCR_BASE_URL=$OcrBaseUrl",
    "-v", $DbMount,
    "$Image`:latest"
)

$verifyUrl = "http://127.0.0.1:$HostPort"
$response = Invoke-WebRequest -Uri $verifyUrl -UseBasicParsing
if ($response.StatusCode -ne 200) {
    throw "Verification failed for $verifyUrl with status $($response.StatusCode)"
}

Write-Host "Moto release completed."
Write-Host "Commit: $shortHash"
Write-Host "Image: $Image`:latest"
Write-Host "Image: $Image`:$shortHash"
Write-Host "URL: $verifyUrl"
