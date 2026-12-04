# Deployment Plan — Serverless Inventory API

**Author:** Arnold Gavrael Bonardo Situmorang – `24/539797/TK/59872`  
**Track:** Individual Project — Track C: Serverless  
**Target AWS Account & Region:** `5332-6739-2502` / `us-east-1` (US East — N. Virginia)

---

## 1. Prerequisites & Configuration Files

- Active **AWS Academy Sandbox** session (`us-east-1`) with access to **Amazon S3**, **AWS Lambda** (Python 3.12 + Function URL), pre-provisioned **`LabRole`**, and **Amazon CloudWatch Logs**.
- Local tools: `Python 3.12+`, `git`, `curl` (and PowerShell on Windows).
- Repository configuration templates (no real credentials committed):
  - [`requirements.txt`](../requirements.txt) — `boto3>=1.34.0` (pre-installed in AWS Lambda Python 3.12 runtime)
  - [`.env.example`](../.env.example) — environment variable reference
  - [`config/lambda-config.example.json`](../config/lambda-config.example.json) — Lambda, Function URL, and S3 bucket configuration template

---

## 2. Sandbox Service Availability & Trade-offs

| Planned Service | Sandbox Status | Verified Finding | Chosen Replacement |
|---|---|---|---|
| **API Gateway (HTTP API)** | **Denied** (`403`) | `apigateway:PUT` denied (*no identity-based policy allows the action*). | **AWS Lambda Function URL** (`AuthType: NONE`) — managed HTTPS endpoint; Python handles URL routing. |
| **Amazon DynamoDB** | **Denied** (`400`) | `dynamodb:CreateTable` denied (*no identity-based policy allows the action*). | **Amazon S3** private bucket (`inventory-items-533267392502-us-east-1`) with Versioning & SSE-S3 storing `items/{itemId}.json`. |
| **IAM Role Creation** | **Restricted** | `iam:CreateRole` is not granted in the sandbox. | Reuse pre-existing **`LabRole`**. |
| **Lambda + Function URL, S3, CloudWatch Logs** | **Available** | All provisioned and verified live in `us-east-1`. | Core serverless stack. |

---

## 3. Reproducible Deployment Steps

### Option 1 — Automated CLI Script

When AWS CLI sandbox credentials are configured locally:

```powershell
powershell -ExecutionPolicy Bypass -File .\scripts\deploy.ps1 -Region us-east-1
```

### Option 2 — AWS Console Steps (`us-east-1`)

1. **Create Private Amazon S3 Bucket:**
   - Open **Amazon S3 → Create bucket** in `us-east-1`.
   - Bucket name: `inventory-items-533267392502-us-east-1`.
   - Keep **ACLs disabled**, **Block all public access** checked (`On`), **Bucket Versioning** set to **Enable**, and **SSE-S3** default encryption.
2. **Package the Lambda Zip:**
   ```powershell
   python -c "import zipfile; z = zipfile.ZipFile('lambda_function.zip', 'w', zipfile.ZIP_DEFLATED); z.write('src/lambda_function.py', 'lambda_function.py'); z.close()"
   ```
3. **Create & Configure AWS Lambda (`inventory-handler`):**
   - **Author from scratch**, Name: `inventory-handler`, Runtime: `Python 3.12`, Architecture: `x86_64`.
   - Execution role: **Use an existing role** → **`LabRole`**.
   - Under **Additional configurations**: check **Enable function URL**, Auth type: **`NONE`**, Invoke mode: **`BUFFERED`**, leave AWS CORS unchecked (CORS is returned cleanly by `src/lambda_function.py`).
   - **Code → Upload from → .zip file**: upload `lambda_function.zip` → **Save**.
   - **Configuration → Environment variables**: set `BUCKET_NAME = inventory-items-533267392502-us-east-1` and `ITEMS_PREFIX = items/`.

---

## 4. Verification Checklist

1. **Local Unit Tests:** `python -m unittest discover -s tests -v` (`10/10` pass).
2. **Functional CRUD Suite:**
   ```powershell
   powershell -ExecutionPolicy Bypass -File .\scripts\test_api.ps1 `
     -BaseUrl "https://pqh332ckl2jmi2cide56g6x4mu0qvrky.lambda-url.us-east-1.on.aws"
   ```
3. **Security Suite (Direct S3 403, Path Traversal, Validation, HTTPS, Secret Scan):**
   ```powershell
   powershell -ExecutionPolicy Bypass -File .\scripts\test_security_and_recovery.ps1 `
     -Mode Security `
     -BaseUrl "https://pqh332ckl2jmi2cide56g6x4mu0qvrky.lambda-url.us-east-1.on.aws" `
     -BucketName "inventory-items-533267392502-us-east-1" `
     -ItemId "<persisted-item-id>"
   ```
4. **Interactive Demo UI:** Open [`web/index.html`](../web/index.html) in a browser, paste the Function URL, and verify Create / Refresh / Save / Delete live against S3.

---

## 5. Cleanup / Teardown (After Recording Video Demo)

### Option 1 — Automated Cleanup Script
```powershell
powershell -ExecutionPolicy Bypass -File .\scripts\cleanup.ps1 -Region us-east-1
```

### Option 2 — AWS Console / Manual CLI
1. Empty and delete the S3 bucket (delete all object versions too if Versioning is enabled, or use `aws s3api delete-objects` for versioned objects / Console **Empty** button → **Delete bucket**).
2. Delete the Lambda Function URL and Lambda function `inventory-handler`.
3. Delete the CloudWatch Log Group `/aws/lambda/inventory-handler`.
