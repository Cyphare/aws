param(
    [Parameter(Mandatory = $true)]
    [ValidateSet("Security", "PersistenceCheck")]
    [string]$Mode,

    [Parameter(Mandatory = $true)]
    [string]$BaseUrl,

    [string]$BucketName = "inventory-items-533267392502-us-east-1",
    [string]$ItemId = ""
)

$ErrorActionPreference = "Stop"
$Base = $BaseUrl.TrimEnd("/")

function Invoke-CurlStatus {
    param(
        [string]$Method,
        [string]$Url,
        [string]$Body = "",
        [int]$MaxTime = 10
    )
    $args = @("-sS", "--max-time", "$MaxTime", "-w", "`nHTTP_STATUS:%{http_code}`n", "-X", $Method)
    $tmpFile = $null
    try {
        if ($Body -ne "") {
            $tmpFile = [System.IO.Path]::GetTempFileName()
            $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
            [System.IO.File]::WriteAllText($tmpFile, $Body, $utf8NoBom)
            $args += @("-H", "Content-Type: application/json", "--data-binary", "@$tmpFile")
        }
        $args += $Url
        $prevEAP = $ErrorActionPreference
        $ErrorActionPreference = "Continue"
        $raw = & curl.exe @args 2>&1
        $exit = $LASTEXITCODE
        $ErrorActionPreference = $prevEAP
        if ($exit -eq 60 -and $Url.StartsWith("https://")) {
            # Fallback to Python's OpenSSL strict-TLS client if Windows Schannel lacks the root CA
            $pyArgs = @($Url, $Method, $(if ($tmpFile) { $tmpFile } else { "__EMPTY__" }), "$MaxTime")
            $prevEAP2 = $ErrorActionPreference
            $ErrorActionPreference = "Continue"
            $raw = & python -c "
import sys, urllib.request, urllib.error
url, method, body_file, max_t = sys.argv[1], sys.argv[2], sys.argv[3], float(sys.argv[4])
data = open(body_file, 'rb').read() if body_file != '__EMPTY__' else None
headers = {'Content-Type': 'application/json'} if data is not None else {}
req = urllib.request.Request(url, data=data, headers=headers, method=method)
try:
    with urllib.request.urlopen(req, timeout=max_t) as r:
        print(r.read().decode('utf-8', 'replace'))
        print(f'HTTP_STATUS:{r.status}')
except urllib.error.HTTPError as e:
    print(e.read().decode('utf-8', 'replace'))
    print(f'HTTP_STATUS:{e.code}')
" @pyArgs 2>&1
            $exit = $LASTEXITCODE
            $ErrorActionPreference = $prevEAP2
        }
    }
    finally {
        if ($tmpFile -and (Test-Path $tmpFile)) {
            Remove-Item $tmpFile -Force -ErrorAction SilentlyContinue
        }
    }

    $text = ($raw -join "`n")
    $match = [regex]::Match($text, "HTTP_STATUS:(\d+)")
    $status = if ($match.Success) { [int]$match.Groups[1].Value } else { -1 }
    $respBody = ($text -replace "`r?`nHTTP_STATUS:\d+\s*$", "").Trim()
    return [PSCustomObject]@{
        ExitCode = $exit
        Status   = $status
        Body     = $respBody
        Raw      = $text
    }
}

if ($Mode -eq "Security") {
    $lines = @("=== SECURITY & VALIDATION TEST SUITE ===")

    # 1. Direct S3 object access blocked (403)
    $s3ObjUrl = "https://$BucketName.s3.us-east-1.amazonaws.com/items/$ItemId.json"
    $r1 = Invoke-CurlStatus -Method "GET" -Url $s3ObjUrl
    $lines += "1. Direct S3 Object Access: GET $s3ObjUrl -> HTTP $($r1.Status)"
    if ($r1.Status -ne 403) { throw "Expected S3 direct object 403, got $($r1.Status)" }

    # 2. Direct S3 bucket listing blocked (403)
    $s3BucketUrl = "https://$BucketName.s3.us-east-1.amazonaws.com/"
    $r2 = Invoke-CurlStatus -Method "GET" -Url $s3BucketUrl
    $lines += "2. Direct S3 Bucket Root  : GET $s3BucketUrl -> HTTP $($r2.Status)"
    if ($r2.Status -ne 403) { throw "Expected S3 direct bucket 403, got $($r2.Status)" }

    # 3. Path traversal rejected (400)
    $travUrl = "$Base/items/..%2Fsecret"
    $r3 = Invoke-CurlStatus -Method "GET" -Url $travUrl
    $lines += "3. Path Traversal Attempt : GET /items/..%2Fsecret -> HTTP $($r3.Status) $($r3.Body)"
    if ($r3.Status -ne 400) { throw "Expected 400 on path traversal, got $($r3.Status)" }

    # 4. Invalid inputs rejected (400)
    $r4a = Invoke-CurlStatus -Method "POST" -Url "$Base/items" -Body '{"name":"Probe","stock":-5}'
    $lines += "4. Negative Stock Payload : POST /items {stock:-5} -> HTTP $($r4a.Status) $($r4a.Body)"
    if ($r4a.Status -ne 400) { throw "Expected 400 on negative stock, got $($r4a.Status)" }

    $r4b = Invoke-CurlStatus -Method "POST" -Url "$Base/items" -Body '{"name":"Probe","stock":true}'
    $lines += "5. Boolean Stock Payload  : POST /items {stock:true} -> HTTP $($r4b.Status) $($r4b.Body)"
    if ($r4b.Status -ne 400) { throw "Expected 400 on boolean stock, got $($r4b.Status)" }

    $r4c = Invoke-CurlStatus -Method "POST" -Url "$Base/items" -Body '{bad json'
    $lines += "6. Malformed JSON Payload : POST /items {bad json -> HTTP $($r4c.Status) $($r4c.Body)"
    if ($r4c.Status -ne 400) { throw "Expected 400 on malformed JSON, got $($r4c.Status)" }

    # 5. Plaintext HTTP refused or non-200
    $httpBase = $Base -replace "^https://", "http://"
    $r5 = Invoke-CurlStatus -Method "GET" -Url "$httpBase/health" -MaxTime 5
    if ($r5.Status -eq 200) { throw "Expected plaintext HTTP to be refused/redirected, got 200!" }
    $httpSummary = if ($r5.ExitCode -ne 0) { "Connection refused/timed out (exit $($r5.ExitCode))" } else { "HTTP $($r5.Status)" }
    $lines += "7. Plaintext HTTP Check   : GET $httpBase/health -> $httpSummary (HTTPS enforced)"

    # 6. Repo secret scan
    $repoRoot = Resolve-Path (Join-Path $PSScriptRoot "..")
    $tracked = git -C $repoRoot ls-files
    $secretPattern = "(AKIA[0-9A-Z]{16}|ASIA[0-9A-Z]{16}|aws_secret_access_key\s*=|aws_session_token\s*=)"
    $leaks = @()
    foreach ($file in $tracked) {
        $full = Join-Path $repoRoot $file
        if (Test-Path $full) {
            $hit = Select-String -Path $full -Pattern $secretPattern -SimpleMatch:$false -ErrorAction SilentlyContinue
            if ($hit) { $leaks += $file }
        }
    }
    if ($leaks.Count -gt 0) { throw "Secret leak detected in: $($leaks -join ', ')" }
    $lines += "8. Repository Secret Scan : 0 exposed AWS keys or session tokens across $($tracked.Count) tracked files"
    $lines += ""
    $lines += "ALL 8 SECURITY CHECKS PASSED."
    $lines
}
elseif ($Mode -eq "PersistenceCheck") {
    if (-not $ItemId) { throw "Specify -ItemId for PersistenceCheck mode." }
    $rItem = Invoke-CurlStatus -Method "GET" -Url "$Base/items/$ItemId"
    $rList = Invoke-CurlStatus -Method "GET" -Url "$Base/items"
    if ($rItem.Status -ne 200) { throw "Expected 200 for GET /items/$ItemId, got $($rItem.Status)" }
    if ($rList.Status -ne 200) { throw "Expected 200 for GET /items, got $($rList.Status)" }
    Write-Output "GET /items/$ItemId -> HTTP $($rItem.Status): $($rItem.Body)"
    Write-Output "GET /items -> HTTP $($rList.Status): $($rList.Body)"
}
