param(
    [string]$Region = "us-east-1",
    [string]$BucketName = "",
    [string]$ItemsPrefix = "items/",
    [string]$FunctionName = "inventory-handler",
    [string]$RoleName = "LabRole"
)

$ErrorActionPreference = "Stop"
$AccountId = (aws sts get-caller-identity --query Account --output text).Trim()
if (-not $AccountId) { throw "Unable to resolve AWS Account ID. Configure AWS CLI credentials first." }

if (-not $BucketName) {
    $BucketName = "inventory-items-$AccountId-$Region"
}
$RoleArn = "arn:aws:iam::${AccountId}:role/$RoleName"
$ZipPath = Join-Path $PSScriptRoot "..\lambda_function.zip"

Write-Output "[1/4] Packaging src/lambda_function.py -> $ZipPath"
python -c "import zipfile; z = zipfile.ZipFile(r'$ZipPath', 'w', zipfile.ZIP_DEFLATED); z.write(r'src\lambda_function.py', 'lambda_function.py'); z.close()"

Write-Output "[2/4] Ensuring private S3 bucket '$BucketName' exists in $Region"
$bucketExists = $true
try { aws s3api head-bucket --bucket $BucketName --region $Region 2>$null | Out-Null } catch { $bucketExists = $false }
if (-not $bucketExists) {
    if ($Region -eq "us-east-1") {
        aws s3api create-bucket --bucket $BucketName --region $Region | Out-Null
    } else {
        aws s3api create-bucket --bucket $BucketName --region $Region --create-bucket-configuration "LocationConstraint=$Region" | Out-Null
    }
}
aws s3api put-public-access-block --bucket $BucketName --public-access-block-configuration "BlockPublicAcls=true,IgnorePublicAcls=true,BlockPublicPolicy=true,RestrictPublicBuckets=true" | Out-Null

Write-Output "[3/4] Creating or updating Lambda function '$FunctionName'"
$fnExists = $true
try { aws lambda get-function --function-name $FunctionName --region $Region 2>$null | Out-Null } catch { $fnExists = $false }
if (-not $fnExists) {
    aws lambda create-function `
        --function-name $FunctionName `
        --runtime python3.12 `
        --architectures x86_64 `
        --role $RoleArn `
        --handler lambda_function.lambda_handler `
        --zip-file "fileb://$ZipPath" `
        --timeout 10 `
        --memory-size 128 `
        --environment "Variables={BUCKET_NAME=$BucketName,ITEMS_PREFIX=$ItemsPrefix}" `
        --region $Region | Out-Null
} else {
    aws lambda update-function-code --function-name $FunctionName --zip-file "fileb://$ZipPath" --region $Region | Out-Null
    aws lambda wait function-updated --function-name $FunctionName --region $Region
    aws lambda update-function-configuration `
        --function-name $FunctionName `
        --environment "Variables={BUCKET_NAME=$BucketName,ITEMS_PREFIX=$ItemsPrefix}" `
        --region $Region | Out-Null
}

Write-Output "[4/4] Ensuring Function URL (AuthType: NONE) is configured"
$url = ""
try {
    $url = (aws lambda get-function-url-config --function-name $FunctionName --region $Region --query FunctionUrl --output text 2>$null).Trim()
} catch {
    $url = ""
}
if (-not $url) {
    $url = (aws lambda create-function-url-config --function-name $FunctionName --auth-type NONE --invoke-mode BUFFERED --region $Region --query FunctionUrl --output text).Trim()
    aws lambda add-permission --function-name $FunctionName --statement-id FunctionURLAllowPublicAccess --action lambda:InvokeFunctionUrl --principal "*" --function-url-auth-type NONE --region $Region | Out-Null
    aws lambda add-permission --function-name $FunctionName --statement-id FunctionURLAllowPublicInvoke --action lambda:InvokeFunction --principal "*" --invoked-via-function-url --region $Region | Out-Null
}

Write-Output "Deployment complete."
Write-Output "Bucket   : $BucketName"
Write-Output "Function : $FunctionName"
Write-Output "Live URL : $url"
