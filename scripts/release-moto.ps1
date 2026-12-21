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

    Push-Location -LiteralPath $WorkingDirectory
    try {
        & $FilePath @Arguments
        if ($LASTEXITCODE -ne 0) {
            throw "Command failed: $FilePath $($Arguments -join ' ')"
        }
    } finally {
        Pop-Location
    }
}

function Should-ExcludeFromGit {
    param([string]$Path)

    $normalized = $Path -replace "\\", "/"
    return $normalized -match '\.(db|sqlite3?)([.-].*)?$' `
        -or $normalized -like ".idea/*" `
        -or $normalized -like "*.log"
}

Set-Location $RepositoryRoot

$branch = (& git branch --show-current).Trim()
if ($branch -ne "main") {
    throw "Expected branch main, current branch is $branch"
}

$mountSuffix = ":/app/moto.db"
if (-not $DbMount.EndsWith($mountSuffix) -or
    -not (Test-Path -LiteralPath $DbMount.Substring(0, $DbMount.Length - $mountSuffix.Length) -PathType Leaf)) {
    throw "Expected an existing database file mounted at /app/moto.db: $DbMount"
}

$statusLines = & git status --porcelain --untracked-files=all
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
    Invoke-Checked git @("diff", "--cached", "--quiet", "--diff-filter=ACMRT", "--",
        ":(icase)*.db", ":(icase)*.db.*", ":(icase)*.db-*", ":(icase)*.sqlite*")
    if ([string]::IsNullOrWhiteSpace($CommitMessage)) {
        $CommitMessage = "Release moto app"
    }
    Invoke-Checked git @("-C", $RepositoryRoot, "commit", "-m", $CommitMessage)
} else {
    Write-Host "No code or documentation changes to commit."
}

Invoke-Checked git @("-C", $RepositoryRoot, "push", "origin", "main")
$shortHash = (& git -C $RepositoryRoot rev-parse --short HEAD).Trim()

$buildDir = Join-Path $RepositoryRoot "backend"
Invoke-Checked $Maven @("-q", "-DskipTests", "clean", "package") $buildDir
Invoke-Checked docker @("build", "-f", "Dockerfile.release", "-t", "$Image`:latest", "-t", "$Image`:$shortHash", ".") $buildDir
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
