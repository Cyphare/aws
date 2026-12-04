# Serverless Inventory API

AWS Cloud Computing — Individual Project (**Track C: Serverless**)  
**Author:** Arnold Gavrael Bonardo Situmorang (`24/539797/TK/59872`)  
**Live HTTPS Endpoint:** `https://pqh332ckl2jmi2cide56g6x4mu0qvrky.lambda-url.us-east-1.on.aws/`

A serverless CRUD API for managing laboratory equipment and supplies inventory, built on **AWS Lambda Function URL**, **AWS Lambda (Python 3.12)**, **Amazon S3**, **IAM `LabRole`**, and **Amazon CloudWatch Logs** in `us-east-1` (AWS Academy Sandbox Account `5332-6739-2502`).

---

## Why Different Services Were Used (AWS Academy Sandbox Trade-offs)

The initial design targeted **API Gateway + AWS Lambda + Amazon DynamoDB**. During live provisioning in the **AWS Academy Sandbox** (`us-east-1`, role `voclabs`), two services were blocked by sandbox IAM policies:

1. **API Gateway (`403 Access denied to apigateway:PUT`)** → Replaced with **AWS Lambda Function URL** (`AuthType: NONE`).
   - *Trade-off:* Preserves a managed HTTPS endpoint with Payload Format 2.0 events and zero extra service overhead; routing (`GET /health`, `/items`, `/items/{id}`) is handled inside Python instead of an API Gateway route table.
2. **Amazon DynamoDB (`400 not authorized to perform: dynamodb:CreateTable`)** → Replaced with a private **Amazon S3** bucket (`inventory-items-533267392502-us-east-1`) with Bucket Versioning and SSE-S3 enabled, storing one JSON object per item (`items/{itemId}.json`).
   - *Trade-off:* Preserves 100% serverless pay-per-use storage, zero server maintenance, and direct key lookup by `itemId`; listing items (`GET /items`) reads each object under `items/` instead of querying a DynamoDB index, which is fast for small lab inventories.
3. **Custom IAM Role Creation (`iam:CreateRole` unavailable)** → Reused the pre-provisioned **`LabRole`**.

Verbatim sandbox error screenshots are documented in [`evidence/aws-evidence.md`](evidence/aws-evidence.md).

---

## As-Built Architecture

![Serverless Inventory API Architecture](docs/architecture-diagram.png)

```mermaid
flowchart TB
    Client["Client (web/index.html, curl, PowerShell)"] -->|1. HTTPS + JSON| FURL["Lambda Function URL (Auth: NONE)"]
    FURL -->|Payload 2.0| Lambda["AWS Lambda: inventory-handler (Python 3.12)"]
    Lambda <-->|2. PutObject / GetObject / ListObjectsV2 / DeleteObject| S3["Amazon S3: inventory-items-533267392502-us-east-1 (Private, Versioning ON)"]
    LabRole["IAM Role: LabRole"] -.->|Execution permissions| Lambda
    Lambda -->|3. Structured logs| CW["CloudWatch Logs (/aws/lambda/inventory-handler)"]
    Lambda -.->|4. HTTP status + JSON| Client
```

---

## AWS Services Used

| Service | Role in Architecture | Configuration |
|---|---|---|
| **AWS Lambda Function URL** | Public HTTPS entry point | Auth type `NONE`, invoke mode `BUFFERED`, CORS handled in Lambda |
| **AWS Lambda** | Serverless compute & routing | `inventory-handler`, `Python 3.12`, `x86_64`, `BUCKET_NAME`, `ITEMS_PREFIX` |
| **Amazon S3** | Durable serverless item store | Private bucket `inventory-items-533267392502-us-east-1`, Block Public Access `On`, Versioning `Enabled`, SSE-S3 |
| **AWS IAM** | Execution permissions | Pre-provisioned `LabRole` (no static credentials in code or repo) |
| **Amazon CloudWatch Logs** | Execution & error logging | `/aws/lambda/inventory-handler` |

---

## Repository Structure & Configuration Files

| File / Directory | Purpose |
|---|---|
| [`src/lambda_function.py`](src/lambda_function.py) | Lambda handler (`GET /`, `GET /health`, full `/items` CRUD, input validation, controlled `500` error handling) |
| [`tests/test_lambda_function.py`](tests/test_lambda_function.py) | 10 local unit tests mocking S3 (no AWS credentials required) |
| [`web/index.html`](web/index.html) | Lightweight browser UI for interactive demo & live CRUD testing |
| [`requirements.txt`](requirements.txt) | Runtime dependency note (`boto3`, pre-installed in AWS Lambda Python 3.12) |
| [`.env.example`](.env.example) | Environment variable template (placeholder values only, no secrets) |
| [`config/lambda-config.example.json`](config/lambda-config.example.json) | Lambda runtime, Function URL, and S3 bucket configuration reference |
| [`scripts/deploy.ps1`](scripts/deploy.ps1) | Reproducible CLI deployment script (S3 + Lambda + Function URL) |
| [`scripts/cleanup.ps1`](scripts/cleanup.ps1) | Teardown script to empty/delete S3 bucket, Lambda, and CloudWatch log group |
| [`scripts/test_api.ps1`](scripts/test_api.ps1) | 11-step live functional CRUD verification suite |
| [`scripts/test_security_and_recovery.ps1`](scripts/test_security_and_recovery.ps1) | Security (S3 direct-access 403, path traversal, input validation, HTTPS, secret scan) & persistence check suite |
| [`docs/architecture-diagram.png`](docs/architecture-diagram.png) | As-built architecture diagram |
| [`docs/deployment-plan.md`](docs/deployment-plan.md) | Step-by-step AWS Console & CLI deployment and cleanup guide |
| [`evidence/aws-evidence.md`](evidence/aws-evidence.md) | Live screenshots & evaluation logs for Functionality, Persistence, Security, and Failure/Recovery |
| [`presentation/serverless-inventory-api.pptx`](presentation/serverless-inventory-api.pptx) | 8-slide companion PowerPoint overview of architecture, sandbox trade-offs, and test evidence |

---

## API Endpoints

| Method | Path | Action | Success | Error Codes |
|---|---|---|---|---|
| `GET` | `/` or `/health` | Health & endpoint summary | `200 OK` | — |
| `POST` | `/items` | Create item (`name` required, `stock` int >= 0, `location` optional) | `201 Created` | `400` |
| `GET` | `/items` | List all items in `items/` | `200 OK` | `500` (if storage unreachable) |
| `GET` | `/items/{id}` | Get one item by UUID | `200 OK` | `400`, `404` |
| `PUT` | `/items/{id}` | Update `name`, `stock`, and/or `location` | `200 OK` | `400`, `404` |
| `DELETE` | `/items/{id}` | Delete item by UUID | `200 OK` | `400`, `404` |

### Example `curl` Commands

```bash
BASE_URL="https://pqh332ckl2jmi2cide56g6x4mu0qvrky.lambda-url.us-east-1.on.aws"

curl -s "$BASE_URL/health"
curl -s -X POST "$BASE_URL/items" -H "Content-Type: application/json" \
  -d '{"name":"Oscilloscope Tektronix TBS1052C","stock":4,"location":"Lab A - Rack 2"}'
curl -s "$BASE_URL/items"
curl -s -X PUT "$BASE_URL/items/<itemId>" -H "Content-Type: application/json" \
  -d '{"stock":7,"location":"Lab A - Bench 5"}'
curl -s -X DELETE "$BASE_URL/items/<itemId>"
```

---

## Deployment & Testing

1. **Local unit tests** (`10/10` pass with mocked S3):
   ```powershell
   python -m unittest discover -s tests -v
   ```
2. **Deploy** via [`docs/deployment-plan.md`](docs/deployment-plan.md) (AWS Console steps) or [`scripts/deploy.ps1`](scripts/deploy.ps1) (AWS CLI).
3. **Run live tests**:
   ```powershell
   powershell -ExecutionPolicy Bypass -File .\scripts\test_api.ps1 -BaseUrl "<FUNCTION_URL>"
   powershell -ExecutionPolicy Bypass -File .\scripts\test_security_and_recovery.ps1 -Mode Security -BaseUrl "<FUNCTION_URL>" -BucketName "<BUCKET_NAME>" -ItemId "<ITEM_ID>"
   ```

---

## Evaluation Summary

| Evaluation Area | Verified Outcome | Evidence |
|---|---|---|
| **Functionality** | `11/11` live CRUD & negative (`400`/`404`) HTTP checks passed; Lambda Console test `200` | [`evidence/curl-test-output.txt`](evidence/curl-test-output.txt) |
| **Data Persistence** | Items stored as JSON in S3 (`items/{itemId}.json`) survived Lambda container recycle/cold start | [`evidence/screenshots/06-s3-objects.png`](evidence/screenshots/06-s3-objects.png) |
| **Security** | Direct S3 object & bucket access blocked (`403`), Block Public Access `On`, path traversal & invalid types `400`, plaintext HTTP refused, `0` secrets in git | [`evidence/security-test-output.txt`](evidence/security-test-output.txt) |
| **Failure & Recovery** | Simulated `NoSuchBucket` outage returned graceful `500` while `/health` stayed `200`; restoring `BUCKET_NAME` recovered `200` immediately; logged in CloudWatch | [`evidence/failure-recovery-output.txt`](evidence/failure-recovery-output.txt) |

---

## Cleanup (After Video Demo)

Run [`scripts/cleanup.ps1`](scripts/cleanup.ps1) (or follow Section 5 of [`docs/deployment-plan.md`](docs/deployment-plan.md)) to empty/delete the S3 bucket, delete the Lambda Function URL and `inventory-handler`, and delete `/aws/lambda/inventory-handler` in CloudWatch Logs.
