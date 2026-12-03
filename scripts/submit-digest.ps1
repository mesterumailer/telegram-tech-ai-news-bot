param(
    [Parameter(Mandatory = $true)]
    [string]$DigestPath,
    [string]$WorkerBaseUrl = "https://telegram-tech-ai-news-publisher.mesterumailer.workers.dev"
)
$ErrorActionPreference = "Stop"
$resolvedPath = (Resolve-Path -LiteralPath $DigestPath).Path
$rawJson = [System.IO.File]::ReadAllText($resolvedPath, [System.Text.Encoding]::UTF8)
$digest = $rawJson | ConvertFrom-Json
if (-not $digest.batch_id -or -not ($digest.batch_id -is [string])) { throw "batch_id is required." }
if (-not $digest.stories -or $digest.stories.Count -lt 5 -or $digest.stories.Count -gt 10) { throw "Digest must contain between 5 and 10 stories." }
$requiredFields = @("id", "title", "summary", "source_url", "category", "published_at", "image_url", "image_credit", "image_alt", "image_license", "image_license_url")
$seenIds = @{}
foreach ($story in $digest.stories) {
    foreach ($field in $requiredFields) {
        $value = $story.$field
        if ($null -eq $value -or [string]::IsNullOrWhiteSpace([string]$value)) { throw "Story is missing required field '$field'." }
    }
    if ($seenIds.ContainsKey($story.id)) { throw "Duplicate story id: $($story.id)" }
    $seenIds[$story.id] = $true
    foreach ($field in @("source_url", "image_url", "image_license_url")) {
        $uri = $null
        if (-not [System.Uri]::TryCreate([string]$story.$field, [System.UriKind]::Absolute, [ref]$uri)) { throw "Story field '$field' is not a valid absolute URL." }
        if ($uri.Scheme -ne "https") { throw "Story field '$field' must use HTTPS." }
    }
    $published = [DateTimeOffset]::MinValue
    if (-not [DateTimeOffset]::TryParse([string]$story.published_at, [ref]$published)) { throw "Story published_at must be a valid timestamp." }
}
$base = $WorkerBaseUrl.TrimEnd([char]'/')
$submitUri = "$base/admin/submit"
$secureSecret = Read-Host "Enter Worker ADMIN_SECRET" -AsSecureString
$secretPointer = [IntPtr]::Zero
$plainSecret = $null
try {
    $secretPointer = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($secureSecret)
    $plainSecret = [Runtime.InteropServices.Marshal]::PtrToStringBSTR($secretPointer)
    $headers = @{ Authorization = "Bearer $plainSecret" }
    $response = Invoke-RestMethod -Uri $submitUri -Method Post -Headers $headers -ContentType "application/json; charset=utf-8" -Body $rawJson
    $response | ConvertTo-Json -Depth 10
    Write-Host ""
    Write-Host "Digest stored in D1. Cron will publish at most one story per 8-hour run." -ForegroundColor Green
}
finally {
    if ($secretPointer -ne [IntPtr]::Zero) { [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($secretPointer) }
    $plainSecret = $null
    $secureSecret.Dispose()
}
