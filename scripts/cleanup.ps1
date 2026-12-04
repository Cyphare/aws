param(
    [string]$Region = "us-east-1",
    [string]$BucketName = "",
    [string]$FunctionName = "inventory-handler"
)

$ErrorActionPreference = "Stop"
if (-not $BucketName) {
    $AccountId = (aws sts get-caller-identity --query Account --output text).Trim()
    if (-not $AccountId) { throw "Specify -BucketName or configure AWS CLI credentials." }
    $BucketName = "inventory-items-$AccountId-$Region"
}

Write-Output "=== Cleaning up Serverless Inventory API resources in $Region ==="

Write-Output "[1/4] Emptying and deleting S3 bucket: $BucketName"
aws s3 rm "s3://$BucketName" --recursive --region $Region 2>$null
aws s3api delete-bucket --bucket $BucketName --region $Region

Write-Output "[2/4] Deleting Lambda Function URL config (if present)"
aws lambda delete-function-url-config --function-name $FunctionName --region $Region 2>$null

Write-Output "[3/4] Deleting Lambda function: $FunctionName"
aws lambda delete-function --function-name $FunctionName --region $Region

Write-Output "[4/4] Deleting CloudWatch Log Group: /aws/lambda/$FunctionName"
aws logs delete-log-group --log-group-name "/aws/lambda/$FunctionName" --region $Region 2>$null

Write-Output "Cleanup complete. All project AWS resources removed."
