# AWS Deployment & Evaluation Evidence

**Project:** Serverless Inventory API (Track C: Serverless)  
**Author:** Arnold Gavrael Bonardo Situmorang – `24/539797/TK/59872`  
**Verification Date:** December 4, 2026 (`UTC+07:00`)

---

## 1. Live Deployment Metadata

| Item | Verified Value |
|---|---|
| **AWS Account ID** | `5332-6739-2502` |
| **AWS Region** | `us-east-1` (US East — N. Virginia) |
| **Federated Sandbox Role** | `voclabs/user5712485=arnoldgavraelbonardo@mail.ugm.ac.id` |
| **Live Public HTTPS Endpoint** | `https://pqh332ckl2jmi2cide56g6x4mu0qvrky.lambda-url.us-east-1.on.aws/` |
| **Lambda Function** | `inventory-handler` (`Python 3.12`, `x86_64`) |
| **Lambda Function ARN** | `arn:aws:lambda:us-east-1:533267392502:function:inventory-handler` |
| **Amazon S3 Bucket** | `inventory-items-533267392502-us-east-1` (Private, Versioning `Enabled`, SSE-S3) |
| **Amazon S3 Bucket ARN** | `arn:aws:s3:::inventory-items-533267392502-us-east-1` |
| **Lambda Execution Role** | `arn:aws:iam::533267392502:role/LabRole` |

---

## 2. Sandbox Service Availability & Trade-offs

| Service | Status | Outcome / Trade-off |
|---|---|---|
| **API Gateway (HTTP API)** | **Denied** (`403`) | `apigateway:PUT` denied by sandbox IAM policy → replaced with **Lambda Function URL** (`AuthType: NONE`), keeping managed HTTPS with routing inside Python. |
| **Amazon DynamoDB** | **Denied** (`400`) | `dynamodb:CreateTable` denied by sandbox IAM policy → replaced with private **Amazon S3** bucket storing `items/{itemId}.json` with Versioning & SSE-S3. |
| **IAM Role Creation** | **Restricted** | `iam:CreateRole` denied → reused pre-provisioned **`LabRole`**. |
| **Lambda + Function URL, S3, CloudWatch Logs** | **Available** | Provisioned and verified live in `us-east-1`. |

- Sandbox denial screenshots: [`01-dynamodb-access-denied.png`](screenshots/01-dynamodb-access-denied.png), [`02-apigateway-access-denied.png`](screenshots/02-apigateway-access-denied.png).
- Provisioned setup screenshots: [`03-s3-bucket.png`](screenshots/03-s3-bucket.png), [`04-lambda-function-url.png`](screenshots/04-lambda-function-url.png), [`07-iam-labrole.png`](screenshots/07-iam-labrole.png).

---

## 3. Evaluation Evidence

### 3.1 Functionality (API CRUD & Console Test)
- **Lambda Console Test (`list-items`):** Returned `Executing function: succeeded`, `statusCode: 200`, `{"items": [], "count": 0}` ([`05-lambda-console-test.png`](screenshots/05-lambda-console-test.png)).
- **Live HTTPS CRUD Suite (`scripts/test_api.ps1`):** All **11/11** checks passed against `https://pqh332ckl2jmi2cide56g6x4mu0qvrky.lambda-url.us-east-1.on.aws/` — `GET /` (`200`), `GET /items` (`200`), `POST /items` x2 (`201`), invalid `POST /items` (`400`), `GET /items` (`200`), `PUT /items/{id}` (`200`), missing `PUT` (`404`), `DELETE /items/{id}` (`200`), missing `DELETE` (`404`), and final `GET /items` (`200`).
- Verbatim log: [`curl-test-output.txt`](curl-test-output.txt) | Screenshot: [`08-curl-test-output.png`](screenshots/08-curl-test-output.png).

### 3.2 Data Persistence
- Created and updated item `68b47fad-0f91-49fc-8b07-7de30261d32f` (`Oscilloscope Tektronix TBS1052C`, `stock: 7`, `location: Lab A - Bench 5`) stored as `items/68b47fad-0f91-49fc-8b07-7de30261d32f.json` (`136.0 B`) in S3 ([`06-s3-objects.png`](screenshots/06-s3-objects.png)).
- Verified persistence **across a Lambda execution container recycle (cold start)** triggered by environment variable updates: `GET /items/68b47fad-0f91-49fc-8b07-7de30261d32f` and `GET /items` both returned `HTTP 200` with identical persisted state.

### 3.3 Security
- **S3 Bucket Privacy:** Block all public access is `On` across all 4 settings ([`10-s3-security-block-public.png`](screenshots/10-s3-security-block-public.png)).
- **Live Security Suite (`scripts/test_security_and_recovery.ps1 -Mode Security`):** All **8/8** checks passed:
  1. Direct S3 object access (`https://inventory-items-533267392502-us-east-1.s3.us-east-1.amazonaws.com/items/...`) → `HTTP 403`
  2. Direct S3 bucket listing → `HTTP 403`
  3. Path traversal (`GET /items/..%2Fsecret`) → `HTTP 400` (`Invalid itemId`)
  4. Negative stock (`stock: -5`) → `HTTP 400`
  5. Boolean stock (`stock: true`) → `HTTP 400`
  6. Malformed JSON (`{bad json`) → `HTTP 400`
  7. Plaintext `http://.../health` → refused/timed out (HTTPS enforced)
  8. Repository secret scan → `0` exposed AWS keys or session tokens across all tracked files
- Verbatim log: [`security-test-output.txt`](security-test-output.txt) | Screenshot: [`11-security-test-output.png`](screenshots/11-security-test-output.png).

### 3.4 Failure & Recovery
1. **Injected Outage:** Updated `inventory-handler` environment variable `BUCKET_NAME` to nonexistent `inventory-items-simulated-outage-000`.
2. **Graceful Degradation:** `GET /health` remained `HTTP 200`, while `GET /items` returned a clean controlled `HTTP 500` JSON response `{"error": "Storage backend unavailable", "code": "NoSuchBucket"}` without leaking stack traces or internal bucket details.
3. **Recovery & CloudWatch Logs:** Restored `BUCKET_NAME = inventory-items-533267392502-us-east-1` (forcing a new Lambda container); `GET /items/{id}` and `GET /items` immediately returned `HTTP 200` with `stock: 7` intact.
4. **CloudWatch Invocation Trace:** Lambda Monitor shows `23` invocations across 3 distinct log streams (including the outage stream `40b42cc205b94724880c817aea68595c` at `15:12:48Z` and the recovered cold-start stream `ff2f3c63c48c47d7904406ea1a985bb0` at `15:16:16Z`).
- Verbatim log: [`failure-recovery-output.txt`](failure-recovery-output.txt) | Screenshots: [`12-failure-recovery-output.png`](screenshots/12-failure-recovery-output.png), [`13-cloudwatch-logs.png`](screenshots/13-cloudwatch-logs.png).
