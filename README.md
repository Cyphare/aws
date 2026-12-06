# Serverless Inventory API

**Name:** Arnold Gavrael Bonardo Situmorang (`24/539797/TK/59872`)  
**Repository:** `github.com/Cyphare/aws`  
**Live HTTPS Endpoint:** `https://pqh332ckl2jmi2cide56g6x4mu0qvrky.lambda-url.us-east-1.on.aws/`

A serverless CRUD API for managing laboratory equipment and supplies inventory, deployed in `us-east-1` (AWS Academy Sandbox Account `5332-6739-2502`) using AWS Lambda Function URL, AWS Lambda (Python 3.12), Amazon S3, IAM `LabRole`, and Amazon CloudWatch Logs.

---

## 1. Use Case

This project is an inventory service for equipment or supplies, such as items kept in a lab. A user can add an item, list all items, view one item, update an item's stock or location, and delete an item.

A simple cloud API fits a small lab because stock counts and storage locations stay in one place instead of separate spreadsheets. Requests that omit required fields or send invalid values are rejected immediately so the stored inventory stays clean.

---

## 2. Chosen Track: Serverless

This project uses **Track C: Serverless** in AWS region `us-east-1`. Serverless means AWS runs and manages the underlying servers while I only provide code and configuration. AWS bills based on requests and execution duration, which fits an API with light lab traffic and removes the need to maintain an operating system or database server. The general trade-offs are less control over the runtime environment, a 15-minute maximum execution time per Lambda run, and a slower first request after a quiet period.

The original design targeted API Gateway, AWS Lambda, and DynamoDB. During provisioning in the AWS Academy sandbox, IAM policies blocked API Gateway (`403 apigateway:PUT`), DynamoDB (`400 dynamodb:CreateTable`), and custom IAM role creation. The final design replaces those services with available serverless equivalents:

| Service | Alternatives | Rationale & Trade-off |
|---|---|---|
| **AWS Lambda (`inventory-handler`)** | Amazon EC2 or ECS Containers | This system only handles requests for a small lab, so running a server 24/7 would waste cost. With Lambda, AWS runs code only when an incoming request arrives and bills based on execution duration. Trade-off: it can take slightly longer to become active again after a long period of inactivity. |
| **Lambda Function URL** | Amazon API Gateway | The AWS Academy sandbox blocks the creation of API Gateway (`403 apigateway:PUT`), so I enabled a Lambda Function URL instead. Trade-off: the code must inspect the URL path itself, and the system lacks built-in API keys or quota limits. |
| **Private Amazon S3 Bucket** | Amazon DynamoDB or Amazon RDS | The sandbox blocks creating DynamoDB tables (`400 dynamodb:CreateTable`), and running an RDS server would incur continuous costs for a small dataset. Storing each item as an individual JSON file inside a private S3 bucket keeps the system low-cost. Trade-off: displaying the full item list requires reading the files one by one, which is fine at small scale but slow at large scale. |
| **Default `LabRole`** | Creating a Custom IAM Role or Embedding Access Keys | Hardcoding AWS passwords or access keys is insecure, while the sandbox does not allow creating new IAM roles. Reusing the default `LabRole` lets Lambda interact with S3 and CloudWatch without storing secrets on GitHub. Trade-off: `LabRole` grants broader permissions than necessary (in production, access should be restricted strictly to this S3 bucket). |
| **Amazon CloudWatch Logs** | Writing Logs Locally | Because Lambda functions lack persistent storage, activity logs saved locally are lost as soon as the container shuts down. CloudWatch Logs automatically records every request and error in one place at no extra setup cost. Trade-off: the logs must be viewed through the AWS Console. |

Verbatim sandbox denial screenshots are documented in [`evidence/aws-evidence.md`](evidence/aws-evidence.md).

---

## 3. Architecture Diagram

![Serverless architecture deployed in the AWS Academy sandbox](docs/architecture-diagram.png)

Clients such as the demo web page ([`web/index.html`](web/index.html)), `curl`, or PowerShell send HTTPS JSON requests to the AWS Lambda Function URL. The Function URL forwards events to `inventory-handler`, which parses the HTTP method and path, validates inputs, and performs item reads, writes, listings, and deletes against a private Amazon S3 bucket. IAM `LabRole` grants Lambda permission to access S3 and emit execution and error streams to Amazon CloudWatch Logs.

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

## 4. AWS Services Used

| AWS Service | Architecture Role | Configuration |
|---|---|---|
| **AWS Lambda Function URL** | Public HTTPS API entry point | Auth type `NONE`, invoke mode `BUFFERED`, CORS headers handled in Python. |
| **AWS Lambda** | Serverless compute & routing | Function `inventory-handler`, runtime `Python 3.12 (x86_64)`, `128 MB`, env `BUCKET_NAME` & `ITEMS_PREFIX`. |
| **Amazon S3** | Durable serverless item store | Private bucket `inventory-items-533267392502-us-east-1`, Block Public Access `On`, Versioning `Enabled`, `SSE-S3`. |
| **AWS IAM** | Service execution identity | Pre-provisioned `LabRole` attached to `inventory-handler`. |
| **Amazon CloudWatch Logs** | Invocation & error telemetry | Log group `/aws/lambda/inventory-handler` recording invocations, latency, and handled errors. |

---

## 5. Data Entity

One entity, **Item**, stored as a single JSON object named after its `itemId` inside the `items/` prefix of the S3 bucket (`items/{itemId}.json`). Lambda generates `itemId` as a UUID string.

| Attribute | Type | Description |
|---|---|---|
| `itemId` | String | Unique item key (UUID generated by Lambda) |
| `name` | String | Name of the item (required, non-empty string) |
| `stock` | Number | Units in stock (non-negative integer, default = `0`) |
| `location` | String | Where the item is kept (optional, default = `""`) |

---

## 6. CRUD Endpoints

| Method | Path | Action | Success | Error Codes |
|---|---|---|---|---|
| `GET` | `/` or `/health` | Return service health and endpoint list | `200` | `-` |
| `POST` | `/items` | Create item (`name` required, `stock >= 0` integer, `location` optional) | `201` | `400` |
| `GET` | `/items` | List all stored items under `items/` | `200` | `500` (storage outage) |
| `GET` | `/items/{id}` | Fetch single item by UUID | `200` | `400`, `404` |
| `PUT` | `/items/{id}` | Update item `name`, `stock`, or `location` | `200` | `400`, `404` |
| `DELETE` | `/items/{id}` | Delete existing item (checks existence first) | `200` | `400`, `404` |

Malformed JSON, missing or blank `name`, negative or boolean `stock`, and invalid item IDs (such as path traversal payloads) return `400`. An unknown item ID or unknown route returns `404`. If the backing S3 bucket is unavailable, `GET /items` returns a controlled `500` error without exposing stack traces or bucket names.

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

## 7. IAM, Network, and Security

- The Function URL accepts HTTPS requests only; plaintext HTTP connections are refused.
- The S3 bucket (`inventory-items-533267392502-us-east-1`) has ACLs disabled, Block all public access `On`, Versioning `Enabled`, and `SSE-S3` default encryption, so direct internet access to the bucket root or item objects returns `403`.
- Lambda accesses S3 and CloudWatch Logs only through `LabRole`, with zero AWS access keys, secret keys, or session tokens stored in code or Git history. `.gitignore` excludes build archives (`*.zip`), Python cache folders, and `.env` files. No VPC is needed because Lambda and S3 are managed AWS services.
- Request validation rejects malformed JSON, blank names, negative or boolean stock values, and path traversal IDs (`..%2Fsecret`) with HTTP `400`.
- There is no login or API key in this version (`AuthType: NONE`), so anyone with the URL can call the API. Outside the sandbox, this would be improved by adding an authorizer or API key and replacing `LabRole` with a minimal IAM role scoped strictly to this single S3 bucket.

---

## 8. Repository Structure and Configuration Files

| Path | Purpose |
|---|---|
| [`src/lambda_function.py`](src/lambda_function.py) | Python 3.12 Lambda handler implementing `/`, `/health`, and `/items` CRUD on S3 with input checks and controlled `500` handling. |
| [`tests/test_lambda_function.py`](tests/test_lambda_function.py) | 10 local unit tests using a mocked S3 client to verify CRUD paths, validation errors, and outage handling without AWS keys. |
| [`web/index.html`](web/index.html) | Lightweight browser client for demonstrating create, list, edit stock/location, and delete calls live during the video demo. |
| [`requirements.txt`](requirements.txt) | Runtime dependency file noting `boto3>=1.34.0` (bundled in AWS Lambda Python 3.12 runtime); tests use the Python standard library. |
| [`.env.example`](.env.example) | Environment variable template with safe placeholder values (`AWS_REGION`, `BUCKET_NAME`, `ITEMS_PREFIX`, `FUNCTION_NAME`, `LAB_ROLE_NAME`, `API_URL`). |
| [`config/lambda-config.example.json`](config/lambda-config.example.json) | Declarative Lambda, Function URL, and S3 configuration template. |
| [`scripts/deploy.ps1`](scripts/deploy.ps1), [`scripts/cleanup.ps1`](scripts/cleanup.ps1) | Reproducible PowerShell deployment script and full teardown script for post-demo cleanup. |
| [`scripts/test_api.ps1`](scripts/test_api.ps1) | 11-step live HTTPS functional CRUD and error-status verification suite (`200`, `201`, `400`, `404`). |
| [`scripts/test_security_and_recovery.ps1`](scripts/test_security_and_recovery.ps1) | 8-check live security suite plus cold-start persistence and fault-injection recovery runner. |
| [`README.md`](README.md), [`docs/`](docs/), [`evidence/`](evidence/) | Project overview, as-built architecture diagram ([`docs/architecture-diagram.png`](docs/architecture-diagram.png)), deployment guide ([`docs/deployment-plan.md`](docs/deployment-plan.md)), evaluation logs, and 13 console/terminal screenshots. |

---

## 9. Deployment and Testing

The stack can be reproduced using the CLI script (`.\scripts\deploy.ps1 -Region us-east-1`) or manually through the AWS Console (detailed in [`docs/deployment-plan.md`](docs/deployment-plan.md)):

1. Run the 10 mocked unit tests locally and package `src/lambda_function.py` into `lambda_function.zip`:
   ```powershell
   python -m unittest discover -s tests -v
   ```
2. Create a private Amazon S3 bucket (`inventory-items-533267392502-us-east-1`) with ACLs disabled, Block all public access `On`, Versioning `Enabled`, and `SSE-S3` encryption.
3. Create Lambda function `inventory-handler` (`Python 3.12`, `x86_64`, `128 MB`) using existing role `LabRole`, and enable a Function URL (`AuthType: NONE`, `BUFFERED`).
4. Upload `lambda_function.zip` to `inventory-handler` and configure environment variables `BUCKET_NAME` and `ITEMS_PREFIX=items/`.
5. Verify the live deployment via PowerShell scripts or interactively through [`web/index.html`](web/index.html):
   ```powershell
   powershell -ExecutionPolicy Bypass -File .\scripts\test_api.ps1 -BaseUrl "<FUNCTION_URL>"
   powershell -ExecutionPolicy Bypass -File .\scripts\test_security_and_recovery.ps1 -Mode Security -BaseUrl "<FUNCTION_URL>" -BucketName "<BUCKET_NAME>" -ItemId "<ITEM_ID>"
   ```

---

## 10. Evaluation Summary

Every evaluation category was verified live in the AWS Academy sandbox:

| Category | Verification Scope | Measured Outcome | Evidence |
|---|---|---|---|
| **Sandbox Discovery** | Attempted API Gateway & DynamoDB setup | Verified `403 apigateway:PUT` and `400 dynamodb:CreateTable` denials. | [`evidence/aws-evidence.md`](evidence/aws-evidence.md) |
| **Unit Tests** | `python -m unittest discover -s tests -v` | 10/10 mocked unit tests passed without AWS credentials. | [`tests/test_lambda_function.py`](tests/test_lambda_function.py) |
| **Functionality** | Lambda Console `list-items` event & `scripts/test_api.ps1` | Console test returned `200`; 11/11 live HTTPS CRUD & negative (`400`/`404`) checks passed. | [`evidence/curl-test-output.txt`](evidence/curl-test-output.txt) |
| **Data Persistence** | S3 object inspection across Lambda restarts | Item `68b47fad-0f91-49fc-8b07-7de30261d32f.json` (`136.0 B`, `stock: 7`) survived env-triggered Lambda restart. | [`evidence/screenshots/06-s3-objects.png`](evidence/screenshots/06-s3-objects.png) |
| **Security** | S3 Console + `scripts/test_security_and_recovery.ps1` | 8/8 checks passed: direct S3 bucket/object `403`, invalid inputs & path traversal `400`, HTTP refused, `0` leaked keys across 25 tracked files. | [`evidence/security-test-output.txt`](evidence/security-test-output.txt) |
| **Failure & Recovery** | Nonexistent `BUCKET_NAME` fault injection & restore | `/health` stayed `200`, `/items` returned controlled `500` (`NoSuchBucket`), restoring `BUCKET_NAME` recovered `200` immediately; CloudWatch recorded 23 invocations across 3 streams. | [`evidence/failure-recovery-output.txt`](evidence/failure-recovery-output.txt), [`evidence/screenshots/13-cloudwatch-logs.png`](evidence/screenshots/13-cloudwatch-logs.png) |

---

## 11. Cleanup

After the video demo, run [`scripts/cleanup.ps1`](scripts/cleanup.ps1) or follow Section 5 of [`docs/deployment-plan.md`](docs/deployment-plan.md) to empty and delete the S3 bucket (including object versions), delete the Lambda Function URL and `inventory-handler`, and delete `/aws/lambda/inventory-handler` in CloudWatch Logs.
