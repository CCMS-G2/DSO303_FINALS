# Campus Complaint Management System (CCMS)

**A cloud-native complaint handling platform on AWS**

DSO303 Cloud Native Solution Design · BE Software Engineering · College of Science and Technology, Royal University of Bhutan

Final project report 

| Member | Role and ownership |
|---|---|
| Namgay Wangchuk | Auth Service; AWS infrastructure (Terraform), CI/CD and deployment |
| Dechen Wangdra Sherpa | Complaint Service: lifecycle, assignment, evidence uploads, statistics |
| Dupchu Wangmo | Notification Service (Lambda), database schema, Docker setup |
| Tashi Penjor | Frontend for all three roles, testing and documentation |


Source code: https://github.com/CCMS-G2/DSO303_FINALS · Live application: https://d1m8z0a1mldnmg.cloudfront.net

---

## Contents

1. Summary
2. Problem and objectives
3. What was built
4. Architecture
5. AWS services and how they are used
6. Implementation
7. Deployment and configuration
8. CI/CD
9. Security
10. Monitoring and observability
11. Testing and results
12. Requirements traceability
13. Changes from the proposal
14. Cost
15. Limitations and future work
16. Conclusion
- Appendix A. API reference
- Appendix B. Repository layout
- Appendix C. How to deploy and remove
- Appendix D. Evidence index

---

## 1. Summary

Campus facility problems such as Wi-Fi outages, faulty wiring and leaking taps are usually reported by phone or in chat groups, and many are never followed up. CCMS gives every complaint a reference number, an owner, a status and a full history. Students submit complaints with photo evidence and follow them to resolution. Administrators assign the work to staff and see campus-wide statistics. Staff record progress and how each problem was fixed.

The system is deployed on AWS in the Mumbai region (ap-south-1) as a cloud-native application:

- **Two containerised microservices** (Auth and Complaint) on **Amazon ECS with AWS Fargate**, running two to four tasks each across two Availability Zones behind an internal Application Load Balancer.
- **A serverless Notification Service** on **AWS Lambda**, triggered by complaint events on **Amazon SQS**, with a dead-letter queue, in-app notifications and email through **Amazon SES**.
- **Amazon API Gateway** as the single public API entry point, connected to the private network through a **VPC Link**.
- **Amazon RDS for PostgreSQL** for data, **Amazon S3** for evidence photos (uploaded straight from the browser with pre-signed URLs), and **S3 with CloudFront** for the frontend.
- **AWS CodePipeline and CodeBuild** for three independent delivery pipelines, **Amazon CloudWatch** for logs, metrics, a dashboard and ten alarms, and **Terraform** for all 151 AWS resources.

All Must-have functional requirements from the proposal are implemented and were demonstrated on the live deployment. Sixty automated unit tests pass, with close to 100% line coverage of the business logic.

## 2. Problem and objectives

**Problem.** A campus has no single, trackable channel for facility complaints. Reports are lost or duplicated, students cannot see progress, nobody is clearly responsible, photo evidence is scattered, and management has no data on recurring problems. A traditional single-server web application would also be a single point of failure, would be hard to scale at busy times, and would make users wait while emails are sent.

**Aim.** To design, implement and deploy a cloud-native complaint management system on AWS that demonstrates containerised microservices, event-driven messaging, CI/CD, observability and secure cloud networking.

**Objectives and status**

| # | Objective (from the proposal) | Status |
|---|---|---|
| 1 | Requirements for three roles and the five-stage lifecycle | Done (Section 12) |
| 2 | Architecture of two containerised services and one serverless service | Done (Section 4) |
| 3 | Secure registration, login and role-based access with JWT | Done |
| 4 | Complaint submission, S3 evidence, assignment, status updates, resolution notes | Done |
| 5 | Event-driven notifications with SQS, Lambda and SES, including a dead-letter queue | Done |
| 6 | Deployment in a VPC across two AZs with ECS Fargate, RDS, API Gateway and CloudFront | Done |
| 7 | Automated build, test and deploy with CodePipeline and CodeBuild | Done (three pipelines) |
| 8 | Structured logging, dashboard and alarms in CloudWatch | Done |
| 9 | Scalability and resilience validation | Test scripts written; results in Section 11 |

## 3. What was built

### Users and lifecycle

| Role | What they can do |
|---|---|
| Student | Register with a college email, submit a complaint with up to three photos, list and filter their own complaints, see the full history, receive notifications, close a resolved complaint |
| Staff | See only the complaints assigned to them, accept one (In Progress), add progress notes, resolve with a required resolution note |
| Administrator | See all complaints with filters, assign or reassign staff, close resolved complaints, view statistics and the overdue list, manage users, categories and locations |

```
SUBMITTED --(admin assigns)--> ASSIGNED --(staff accepts)--> IN_PROGRESS
          --(staff resolves with note)--> RESOLVED --(student or admin closes)--> CLOSED
```

The Complaint Service enforces these transitions and role permissions. Any other transition is rejected with HTTP 409 Conflict, and any action by the wrong role or user with HTTP 403. Every change is written to a status history table with the user, time and note.

### Application screens

| | |
|---|---|
| ![Sign in](evidence/app-login.png) | ![Complaint with photo](evidence/app-student-complaint-detail.png) |
| Sign-in page, served by CloudFront | Student complaint with photo evidence and history |
| ![Assign](evidence/app-admin-assign.png) | ![Overview](evidence/app-admin-overview.png) |
| Administrator assigns staff | Administrator overview: counts, average resolution time, overdue list |

## 4. Architecture

![CCMS AWS architecture](architecture-diagram.png)

*Figure 1. CCMS on AWS (ap-south-1). The editable source is `ccms-architecture-aws.json` in the repository root.*

### Layers

| Layer | Components | Where it runs |
|---|---|---|
| Presentation | HTML, CSS and JavaScript single-page app | Private S3 bucket behind CloudFront (Origin Access Control) |
| Entry | API Gateway HTTP API, VPC Link | AWS-managed, regional |
| Application | Auth Service and Complaint Service on ECS Fargate, internal ALB | Private app subnets in ap-south-1a and 1b |
| Event processing | SQS queue and dead-letter queue, two notification Lambdas, SES | Managed services; Lambdas attached to the private app subnets |
| Data | RDS PostgreSQL 16, S3 evidence bucket | Private DB subnets; S3 reached through a gateway endpoint |
| Operations | CloudWatch, X-Ray, SNS, CloudTrail, CodePipeline, CodeBuild, ECR, Secrets Manager, IAM, Budgets | AWS-managed |

### Network (VPC 10.0.0.0/16)

| Subnet tier | ap-south-1a | ap-south-1b | Contains |
|---|---|---|---|
| Public | 10.0.1.0/24 | 10.0.2.0/24 | Internet Gateway route, one NAT Gateway (AZ-a) |
| Private app | 10.0.11.0/24 | 10.0.12.0/24 | ECS tasks, internal ALB, VPC Link and Lambda network interfaces |
| Private DB | 10.0.21.0/24 | 10.0.22.0/24 | RDS subnet group |

Only CloudFront and API Gateway are reachable from the internet. Nothing inside the VPC has a public IP. An S3 gateway endpoint keeps S3 traffic off the NAT Gateway.

### Request paths

1. **Page load.** Browser → CloudFront (HTTPS) → private S3 frontend bucket.
2. **API call.** Browser → API Gateway (HTTPS, JWT) → VPC Link → internal ALB → Auth or Complaint task, chosen by path (`/api/auth/*` and `/api/users*` to Auth; `/api/complaints*`, `/api/categories`, `/api/locations` and `/api/stats/*` to Complaint).
3. **Photo upload.** The Complaint Service returns a pre-signed S3 URL valid for five minutes. The browser uploads the photo directly to the private evidence bucket, so large files never pass through the containers.
4. **Service to service.** The Complaint Service calls the Auth Service's internal `/internal/users/{id}` endpoint through the internal ALB to check a staff member before assigning them. This route is not exposed through API Gateway.
5. **Events.** After each submission, assignment or status change, the Complaint Service publishes an event to SQS and returns to the user immediately. SQS triggers the consumer Lambda, which saves in-app notifications in RDS and sends email through SES.
6. **Notifications.** `GET /api/notifications` and `PATCH /api/notifications/{id}/read` are routed by API Gateway straight to a second Lambda function.

### Key design decisions

| Decision | Reason |
|---|---|
| ECS Fargate rather than EKS | Two services do not justify the EKS control-plane cost (about USD 73 per month) or Kubernetes operations. Fargate still gives scheduling, health checks, rolling deploys and auto scaling without servers. |
| Lambda for notifications | The work is short, triggered by events and bursty. Lambda integrates natively with SQS (batching, retries, partial batch failures) and costs nothing when idle. |
| SQS between Complaint and Notification | Decoupling: a complaint is saved even if email is slow or failing. Failed messages are retried three times and then kept in a dead-letter queue. |
| RDS PostgreSQL rather than DynamoDB | The data is relational, and statistics need joins and aggregates. One instance holds three schemas, one per service (database-per-service without the cost of three instances). |
| Internal ALB behind API Gateway | Services are never exposed directly. API Gateway provides HTTPS, CORS and throttling in one place. |
| Pre-signed S3 uploads | The browser uploads directly to S3. The bucket stays private and the containers stay small. |
| Terraform | The whole environment can be rebuilt or removed with one command, which keeps cost low between sessions. |

## 5. AWS services and how they are used

| Service | Role in CCMS | Configuration |
|---|---|---|
| Amazon VPC | Isolated network across two AZs | 6 subnets, 1 NAT Gateway, S3 gateway endpoint |
| Security groups | Firewall chain | VPC Link → ALB → ECS → RDS; Lambda → RDS (Section 9) |
| Amazon ECS on Fargate | Runs the Auth and Complaint containers | 2–4 tasks per service, deployment circuit breaker with rollback, Container Insights |
| Amazon ECR | Private image registry | Scan on push; images tagged with the Git commit |
| Application Load Balancer | Internal path-based routing and health checks | `/health` checked every 15 s, 30 s deregistration delay |
| Amazon API Gateway | Public HTTPS API | HTTP API, VPC Link integration, CORS limited to the CloudFront domain, throttling, access logs |
| Amazon RDS | PostgreSQL 16 database | db.t4g.micro, private, encrypted at rest, schemas `auth`, `complaint` and `notification` |
| Amazon S3 | Evidence photos; frontend hosting; pipeline artifacts; Terraform state | All buckets private with Block Public Access on |
| Amazon CloudFront | Serves the frontend over HTTPS | Origin Access Control: only this distribution may read the bucket |
| Amazon SQS | Complaint event queue | SSE encryption, visibility timeout 180 s, dead-letter queue after 3 receives |
| AWS Lambda | Event consumer and notification API | Node.js 22, 256 MB, in the private subnets, X-Ray tracing, partial batch failure reporting |
| Amazon SES | Notification email | Verified sender (sandbox mode) |
| Amazon CloudWatch | Logs, metrics, dashboard and alarms | 14-day log retention, CCMS-Overview dashboard, 10 alarms |
| Amazon SNS | Alarm delivery | `ccms-alerts` topic with a confirmed email subscription |
| AWS X-Ray | Traces of the Lambda functions | Active tracing |
| AWS Secrets Manager | Database credentials and JWT secret | Injected into tasks at start-up, never in task definitions or Git |
| AWS IAM | Least-privilege roles | One task role per service, one Lambda role, one CodeBuild role per project |
| AWS CodePipeline and CodeBuild | CI/CD | Three pipelines, each triggered by changes to its own folder |
| AWS CloudTrail | Audit of account activity | Event history |
| AWS Budgets | Cost control | USD 20 per month, alert at 80% of forecast |

## 6. Implementation

### Services

| Service | Runtime | Data owned | Responsibilities |
|---|---|---|---|
| Auth Service | Node.js 22, Express, container | `auth.users` | Registration (college email domain only), login, JWT issue, user management, internal user lookup |
| Complaint Service | Node.js 22, Express, container | `complaint.*` (complaints, categories, locations, attachments, notes, status history) | Lifecycle rules, assignment, notes, pre-signed uploads, statistics, event publishing |
| Notification Service | Node.js 22, two Lambda functions (local Express version for development) | `notification.notifications` | Consume events, save in-app notifications idempotently, send email, serve the notification list |
| Frontend | HTML, CSS, JavaScript (no framework) | – | All screens for the three roles, responsive down to phone width |

### AWS SDK usage

The services use the AWS SDK for JavaScript v3 directly:

- `@aws-sdk/s3-request-presigner` with `PutObjectCommand` and `GetObjectCommand`: short-lived upload and view links for evidence photos, restricted to JPEG or PNG up to 5 MB.
- `@aws-sdk/client-sqs` `SendMessageCommand`: the Complaint Service publishes `COMPLAINT_SUBMITTED`, `COMPLAINT_ASSIGNED` and `COMPLAINT_STATUS_CHANGED` events.
- `@aws-sdk/client-sesv2` `SendEmailCommand`: the consumer Lambda sends email when a sender is configured.
- CloudWatch Embedded Metric Format: the consumer Lambda writes the `NotificationsSent` business metric straight from its logs.

The same code runs locally and on AWS. Environment variables select the backing service: an HTTP call instead of SQS, MailHog instead of SES, and disk storage instead of S3 (`eventBus.js` chooses the transport).

### Code quality

- **Business rules are separate from HTTP code.** Lifecycle transitions, permissions, image checks and list filters live in `rules.js` and `validation.js`, and are unit tested without a database.
- **Parameterised SQL everywhere** (`pg` with `$1` placeholders), so no user input is concatenated into a query.
- **Database transactions** wrap each status change and its history row.
- **Idempotent event handling.** Each notification row has a unique `(event_id, user_id)` key, and duplicates are ignored, because SQS delivers at least once.
- **Partial batch failures.** The consumer returns `batchItemFailures`, so only failed messages are retried.
- **Structured JSON logs** with a request ID on every line, and Helmet security headers.
- **Containers** use `node:22-alpine` and run as a non-root user.

### Database

One RDS instance holds three schemas, one per service. Each service reads and writes only its own schema. References across services, such as `complaints.student_id`, are stored as IDs and checked through the Auth Service's internal API rather than enforced as cross-schema foreign keys. `status` and `role` are PostgreSQL enum types, and indexes support the main queries (by student, by assigned staff and status, by status and date for overdue checks, and unread notifications by user). Reference numbers come from a sequence, for example `CMP-2026-000001`.

## 7. Deployment and configuration

All infrastructure is code in `infra/terraform`, split into twelve modules: `network`, `ecr`, `database`, `secrets`, `messaging`, `cdn`, `storage`, `ecs`, `notification`, `api`, `monitoring` and `cicd`. State is kept in a versioned S3 bucket with native S3 locking.

`scripts/aws-up.sh` deploys the whole system in about 20 minutes:

1. Build the two service images and push them to ECR.
2. `terraform apply`: 151 resources.
3. Run a one-off ECS task that loads the schema and seed data into RDS from inside the VPC.
4. Roll out the ECS services and print the CloudFront URL.

`scripts/aws-down.sh` removes everything except the state bucket. Personal values (AWS profile, state bucket, email addresses) live in git-ignored `terraform.tfvars` and `backend.hcl` files, with committed `.example` templates, so every member could deploy to their own account.

Terraform writes the frontend's `config.js` with the API Gateway URL. The ECS services ignore changes to `task_definition` and `desired_count` in Terraform: after creation, CodePipeline owns the running image and auto scaling owns the task count.

## 8. CI/CD

| Change under | Pipeline | Stages |
|---|---|---|
| `services/auth-service/**` | `ccms-auth-service` | Source (GitHub) → Build (CodeBuild: `npm ci`, `npm audit`, unit tests, Docker build, push to ECR tagged with the commit) → Deploy (ECS rolling update) |
| `services/complaint-service/**` | `ccms-complaint-service` | Same as above |
| `frontend/**` | `ccms-frontend` | Source → Deploy (syntax check, copy to S3, CloudFront invalidation) |

The pipelines are CodePipeline V2 with file-path trigger filters, so a change deploys only the component that changed. GitHub is connected through an AWS CodeStar connection, so no AWS keys are stored in GitHub. ECS deploys with 100% minimum healthy tasks, and the deployment circuit breaker rolls back automatically if new tasks fail health checks. Each image is tagged with its commit hash, so any earlier version can be redeployed.

Work was done on feature branches and merged to `main` through pull requests, so every deployment can be traced to a PR in the repository history.

| | |
|---|---|
| ![Pipelines](evidence/codepipeline-pipelines.png) | ![Pipeline stages](evidence/codepipeline-complaint-service.png) |

## 9. Security

| Area | Measures |
|---|---|
| Authentication | Passwords hashed with bcrypt (cost 12). JWTs valid for one hour. Student registration limited to the college email domain. Staff and administrator accounts are created only by administrators. |
| Authorisation | Role check on every route plus ownership checks: students see only their own complaints and staff only their assigned ones, so changing an ID in the URL does not expose other records. |
| Network | ECS tasks, Lambdas and RDS in private subnets with no public IPs. The ALB is internal. RDS is not publicly accessible. |
| Security groups | VPC Link → ALB (port 80) → ECS (3000, 3001) → RDS (5432). The Lambda security group has no inbound rules and may reach RDS only. |
| IAM | Least privilege. The Complaint task role may only put and get objects under `uploads/` in the evidence bucket and send to the event queue. The Auth task role has no AWS permissions. The Lambda role may only consume that queue, send email and write logs and traces. |
| Data protection | HTTPS through CloudFront and API Gateway. Encryption at rest for RDS (KMS), S3 and SQS. S3 Block Public Access on. Pre-signed URLs expire after five minutes. |
| Secrets | Database credentials and the JWT secret in Secrets Manager, injected into tasks at start-up. `.env`, `terraform.tfvars` and `backend.hcl` are git-ignored. |
| Application | Input validation, parameterised queries, output escaping in the frontend, CORS limited to the CloudFront domain, Helmet headers, API Gateway throttling. |
| Supply chain | ECR scan on push, `npm audit` in every build, small Alpine base images, non-root containers. |
| Audit | Every lifecycle change in `complaint_status_history`; account activity in CloudTrail. |

## 10. Monitoring and observability

- **Logs.** Each service writes structured JSON to its own log group (`/ccms/auth-service`, `/ccms/complaint-service`, the two Lambda groups, API Gateway access logs and the migrate task), kept for 14 days. A request can be followed across services in CloudWatch Logs Insights by its `requestId`.
- **Metrics.** Container Insights (CPU and memory per service), ALB healthy targets, API Gateway requests, latency and errors, SQS depth and message age, Lambda errors and duration, RDS CPU, connections and storage, and the `NotificationsSent` business metric.
- **Dashboard.** `CCMS-Overview` shows all of the above on one page.
- **Tracing.** X-Ray traces for both Lambda functions.

| Alarm | Condition |
|---|---|
| `ccms-api-5xx` | API Gateway 5xx errors above threshold |
| `ccms-auth-unhealthy-targets`, `ccms-complaint-unhealthy-targets` | At least 1 unhealthy target |
| `ccms-auth-cpu-high`, `ccms-complaint-cpu-high` | Average CPU above 80% (auto scaling acts at 60%) |
| `ccms-dlq-not-empty` | At least 1 message in the dead-letter queue |
| `ccms-event-backlog` | Oldest queue message older than 5 minutes |
| `ccms-notification-errors` | 3 or more Lambda errors in 5 minutes |
| `ccms-rds-cpu-high` | RDS CPU above 80% |
| `ccms-rds-storage-low` | Free storage below 2 GB |

All alarms send email through the `ccms-alerts` SNS topic. AWS Budgets sends a separate cost alert.

| | |
|---|---|
| ![Dashboard](evidence/cloudwatch-dashboard-top.png) | ![Alarms](evidence/cloudwatch-alarms-ccms.png) |

## 11. Testing and results

| Level | What | Result |
|---|---|---|
| Unit | Jest: lifecycle transitions and permissions, image and list-filter rules, registration validation, notification idempotency and messages | 60 tests pass (Auth 19, Complaint 34, Notification 7). Line coverage: Auth 100%, Complaint 100%, Notification 96%. They run in every CodeBuild build. |
| API end to end | `scripts/demo-e2e.sh` against the live API: login for all roles, submit with photo, assign, start, resolve, close, an invalid transition (409), notifications for each step | All steps pass |
| Manual, per role | Full lifecycle in the live UI as student, administrator and staff, including on a 390 px phone screen | Pass (Appendix D) |
| Security | Wrong role (403), invalid transition (409), CORS from another origin, private buckets not publicly readable | Pass |
| Failure: stop a task | `scripts/demo.sh kill-task` stops one Auth task while polling login every 2 s | ⟨record result: logins kept returning 200 while ECS replaced the task⟩ |
| Load and scaling | `tests/load/k6-load.js` (`scripts/demo.sh load`), thresholds p95 < 1 s and errors < 1% | ⟨record p95, error rate and whether tasks scaled from 2 to 4⟩ |
| Dead-letter queue | `scripts/demo.sh break-lambda`, submit a complaint, wait for 3 retries | ⟨record: message in DLQ, `ccms-dlq-not-empty` alarm email; `fix-lambda` redrove it⟩ |

Problems found and fixed during testing on AWS:

- **CORS preflight.** A catch-all `ANY /api/{proxy+}` route sent the browser's `OPTIONS` request to the ALB, which returned 404. Replacing it with explicit `GET`, `POST` and `PATCH` routes let API Gateway answer preflights itself.
- **Terraform rolling back pipeline deploys.** A targeted `terraform apply` reset the ECS services to Terraform's own task definitions. Adding `task_definition` to `ignore_changes` made CodePipeline the only owner of the running image.
- **Large phone photos.** A 2.8 MB photo loaded slowly because each view fetches it through a new pre-signed URL. The browser now scales photos over 400 KB down to 1600 px before upload.

## 12. Requirements traceability

### Functional requirements

| ID | Requirement | Status | Where |
|---|---|---|---|
| FR-01 | Student registration with college email | Done | Auth `POST /api/auth/register`, domain check in `validation.js` |
| FR-02 | Log in and log out | Done | `POST /api/auth/login`; token cleared on sign-out |
| FR-03 | Submit complaint with category, title, description, location | Done | `POST /api/complaints` |
| FR-04 | Up to 3 images, JPEG or PNG, 5 MB each | Done | `rules.js` (`MAX_IMAGES`, `MAX_IMAGE_BYTES`), pre-signed uploads |
| FR-05 | Student's own complaints with status filter | Done | `GET /api/complaints?status=` |
| FR-06 | Details, status history, resolution notes | Done | `GET /api/complaints/{id}` |
| FR-07 | Notify student by email and in-app on status change | Done | SQS → Lambda → RDS and SES (email limited to verified addresses in the SES sandbox) |
| FR-08 | Student closes a resolved complaint | Done | `PATCH /status` to `CLOSED` |
| FR-09 | Staff list of assigned complaints | Done | Role-filtered `GET /api/complaints` |
| FR-10 | Staff accepts (In Progress) | Done | Only the assigned staff member |
| FR-11 | Staff progress notes | Done | `POST /api/complaints/{id}/notes` |
| FR-12 | Resolve with required note | Done | Rejected without a note |
| FR-13 | Notify staff on assignment | Done | `COMPLAINT_ASSIGNED` event |
| FR-14 | Admin list with filters (status, category, location, date, staff) | Done | `buildListFilter` |
| FR-15 | Assign or reassign | Done | `PATCH /api/complaints/{id}/assign`, staff checked through the Auth internal API |
| FR-16 | Create, deactivate, change role of users | Done | `POST /api/users`, `PATCH /api/users/{id}` |
| FR-17 | Statistics by status and category, average resolution time | Done | `GET /api/stats/summary` |
| FR-18 | Overdue list, configurable days (default 3) | Done | `GET /api/stats/overdue?days=` |
| FR-19 | Admin closes resolved complaints | Done | |
| FR-20 | Manage categories and locations | Done | Catalogue page |
| FR-21 | Unique reference number | Done | Database sequence, `CMP-YYYY-NNNNNN` |
| FR-22 | Audit trail of every status change | Done | `complaint_status_history` |
| FR-23 | Enforce lifecycle and role rules | Done | `rules.js`; 409 and 403 responses |
| FR-24 | Event to SQS for submission, assignment and status change | Done | `eventBus.js` |

### Non-functional requirements

| ID | Requirement | Status |
|---|---|---|
| NFR-01 | p95 under 1 s | k6 test written; ⟨result⟩ |
| NFR-02 | Scale 2–4 tasks at 60% CPU | Target-tracking policy deployed (evidence: scaling alarms); ⟨load result⟩ |
| NFR-03 | Two AZs, failed task replaced | Tasks spread across both AZs; circuit breaker; ⟨kill-task result⟩ |
| NFR-04 | 3 retries then DLQ | `maxReceiveCount` 3, DLQ alarm |
| NFR-05 | HTTPS, bcrypt, private subnets, least privilege | Done (Section 9) |
| NFR-06 | Responsive on mobile | Done (390 px evidence) |
| NFR-07 | Own Dockerfile, tests and pipeline; ≥ 60% coverage | Done for the two container services; coverage 96–100%. The notification Lambdas are deployed by Terraform rather than a pipeline. |
| NFR-08 | Structured JSON logs with request ID | Done |
| NFR-09 | Same images locally (Docker Compose) and on AWS | Done |
| NFR-10 | Under about USD 100 per month, scaled down outside testing | About USD 125 per month if left running 24/7; about USD 26 per month as actually used (created for sessions and removed afterwards). Budget alert at USD 20 (Section 14). |

## 13. Changes from the proposal

| Proposal | Delivered | Reason |
|---|---|---|
| React frontend with Vite | Plain HTML, CSS and JavaScript | No build step, so the frontend pipeline only copies files. All required screens and behaviour are present. |
| Prisma ORM and Prisma Migrate | `pg` with parameterised SQL; schema in `db/init.sql`, loaded by a one-off ECS task | Fewer moving parts. The SQL schema is used unchanged by Docker Compose and on AWS. |
| Zod validation, pino logging | Hand-written validation in `rules.js` and `validation.js`; a small JSON logger | Same behaviour with fewer dependencies; fully unit tested. |
| JWT signed with RS256 | HS256 with a secret held in Secrets Manager | Simpler key handling for a project of this size. RS256 is the recommended production change. |
| Pipeline migrate and smoke-test stages; Lambda pipeline | Schema loaded at deploy by `aws-up.sh`; Lambdas deployed by Terraform | The schema did not change after the first deploy. ECS health checks and the circuit breaker stop a bad release. |
| Business metrics ComplaintsSubmitted and ComplaintsResolved | `NotificationsSent` only | The same counts are visible in the administrator overview. Adding two more EMF metrics is straightforward. |
| RDS backups kept 7 days | 1 day | Limit of the free-plan account used. A single variable (`db_backup_retention_days`) changes it. |
| S3 lifecycle rule deleting unattached uploads after 1 day | Not added | Future work. |
| Budget alert at USD 80 forecast | USD 20 per month, alert at 80% | Stricter, to protect student credits. |
| Not in the proposal | Added: X-Ray tracing for the Lambdas, CloudTrail audit evidence, client-side photo resizing, a frontend pipeline | Improvements found during implementation. |

## 14. Cost

### Price of each service

On-demand prices for ap-south-1 (Mumbai) in USD, excluding tax. A month is 730 hours. "Our usage" is the deployed configuration at demo-level traffic. Prices change over time; the AWS Pricing Calculator gives current figures.

| Service | Pricing model (ap-south-1) | Our usage | Per day | Per month (24/7) |
|---|---|---|---|---|
| NAT Gateway | USD 0.056 per hour + 0.056 per GB processed | 1 gateway, a few GB | 1.35 | 41.00 |
| Public IPv4 address | USD 0.005 per hour | 1 (the NAT Gateway's Elastic IP) | 0.12 | 3.65 |
| ECS on Fargate | USD 0.04256 per vCPU-hour + 0.004655 per GB-hour | 4 tasks × 0.25 vCPU, 0.5 GB (scales to 8 tasks) | 1.25 | 37.90 |
| Application Load Balancer | USD 0.0239 per hour + 0.008 per LCU-hour | 1 internal ALB, low traffic | 0.60 | 18.00 |
| RDS PostgreSQL | db.t4g.micro about USD 0.021 per hour (Single-AZ); gp3 storage about 0.13 per GB-month | 1 instance, 20 GB, 1-day backups | 0.59 | 17.95 |
| CloudWatch | Logs about USD 0.67 per GB ingested; metrics 0.30 each; alarms 0.10 each; dashboards 3.00 each (10 alarms, 3 dashboards and 5 GB of logs free) | 10 alarms, 1 dashboard, Container Insights, about 1 GB of logs | 0.15 | 3–5 |
| Secrets Manager | USD 0.40 per secret per month + 0.05 per 10,000 calls | 2 secrets | 0.03 | 0.80 |
| ECR | USD 0.10 per GB-month | about 1 GB of images | – | 0.10 |
| S3 | USD 0.025 per GB-month + requests | 4 buckets, under 1 GB | – | under 0.10 |
| API Gateway HTTP API | USD 1.00 per million requests; VPC Link for HTTP APIs is free | Thousands of requests | – | under 0.10 |
| AWS Lambda | USD 0.20 per million requests + 0.0000166667 per GB-second (1 million requests and 400,000 GB-s free every month) | 2 functions, 256 MB | – | 0 (free tier) |
| Amazon SQS | USD 0.40 per million requests (1 million free) | 2 queues | – | 0 (free tier) |
| Amazon SES | USD 0.10 per 1,000 emails | A few dozen emails | – | under 0.01 |
| CloudFront | 1 TB transfer and 10 million requests free every month | Small static site | – | 0 (free tier) |
| CodePipeline V2 | USD 0.002 per action-minute (100 free minutes a month) | 3 pipelines, a few runs | – | about 0 |
| CodeBuild | BUILD_GENERAL1_SMALL about USD 0.005 per minute (100 free minutes a month) | About 4 minutes per build | – | about 0 |
| X-Ray | 100,000 traces recorded free every month | 2 Lambda functions | – | 0 (free tier) |
| SNS | 1,000 email notifications free every month | Alarm emails | – | 0 |
| CloudTrail event history, AWS Budgets (first 2), VPC, subnets, security groups, S3 gateway endpoint, IAM, AWS-managed KMS keys | No charge | | – | 0 |
| **Total** | | | **about 4.10** | **about 125** |

**What we were actually charged.** Cost Explorer (excluding credits) shows about USD 3.20 for the first 21 hours of the deployment: NAT Gateway 1.20, ECS 0.73, ALB 0.65, RDS 0.44, public IPv4 0.18 and Secrets Manager 0.02. That matches the table. All charges were covered by AWS credits.

### Where the money goes and how we kept it low

About 90% of the cost is five hourly items: the NAT Gateway, Fargate, the ALB, RDS and the public IP address. They are charged whether or not anyone uses the system. The serverless and managed parts (Lambda, SQS, API Gateway, SES, CloudFront, X-Ray) cost almost nothing at our traffic, which is one of the practical arguments for using them for bursty work.

Running 24/7, the stack would cost about USD 125 a month, slightly above the proposal's USD 100 estimate (NFR-10). The proposal assumed services would be scaled down outside testing, and we went further: the stack is created only when needed with `aws-up.sh` and removed with `aws-down.sh`. At 8 hours a day for 20 days that is about USD 26 a month. An AWS Budgets alert at USD 20 per month protects the account.

Choices that reduced cost:

- **ECS Fargate instead of EKS** avoided the EKS control-plane charge of USD 0.10 per hour (about USD 73 per month) before running any workload.
- **One NAT Gateway instead of two** saves about USD 41 per month, at the cost of depending on one AZ for outbound traffic.
- **An S3 gateway endpoint** (free) keeps S3 traffic off the NAT Gateway's per-GB charge.
- **Single-AZ RDS on a Graviton db.t4g.micro**: Multi-AZ would double the RDS cost.
- **Smallest Fargate size** (0.25 vCPU, 0.5 GB) with auto scaling, so extra tasks are paid for only under load.
- **14-day log retention** keeps CloudWatch storage small.

Further savings for production: Fargate Spot for non-critical tasks (up to 70% cheaper), a Compute Savings Plan, scaling the services to one task each outside working hours, and stopping RDS when idle.

## 15. Limitations and future work

- **Single-AZ database.** RDS runs in one AZ to save cost; Multi-AZ is a one-setting change.
- **One NAT Gateway.** An outage in ap-south-1a would stop outbound traffic from both AZs.
- **SES sandbox.** Email reaches only verified addresses until production access is granted.
- **Authentication.** No refresh tokens, MFA or self-service password reset. Amazon Cognito is the recommended production alternative.
- **Notifications** appear on refresh and are polled every 60 seconds, not pushed.
- **Single environment.** There is one AWS environment plus local Docker Compose, not separate staging and production.

Future work: RS256 signing, Multi-AZ RDS, the S3 lifecycle rule for abandoned uploads, the two remaining business metrics, a transactional outbox for events, blue/green deployments with CodeDeploy, and AWS WAF in front of CloudFront and API Gateway.

## 16. Conclusion

CCMS replaces informal complaint channels with a single, trackable process in which every complaint has a reference number, an owner, a status and a history. It applies each DSO303 concept to a real need in the system: containers on ECS Fargate for the services, SQS and Lambda for decoupled notifications, RDS and S3 for managed storage, CodePipeline for automated delivery, CloudWatch for observability, and IAM with a private VPC for security. The whole environment is defined in Terraform, so it can be rebuilt in about twenty minutes and removed when it is not needed.

---

## Appendix A. API reference

All routes are under the API Gateway URL. Every route except register and login requires `Authorization: Bearer <JWT>`.

| Method and path | Service | Roles |
|---|---|---|
| `POST /api/auth/register` | Auth | Public |
| `POST /api/auth/login` | Auth | Public |
| `GET /api/auth/me` | Auth | Any |
| `GET /api/users`, `POST /api/users`, `PATCH /api/users/{id}` | Auth | Admin |
| `GET /internal/users/{id}` | Auth | Complaint Service only (internal ALB, not on API Gateway) |
| `POST /api/complaints/uploads` | Complaint | Student (returns a pre-signed URL) |
| `POST /api/complaints` | Complaint | Student |
| `GET /api/complaints` | Complaint | All (filtered by role) |
| `GET /api/complaints/{id}` | Complaint | Owner, assigned staff, admin |
| `PATCH /api/complaints/{id}/assign` | Complaint | Admin |
| `PATCH /api/complaints/{id}/status` | Complaint | Per lifecycle rules |
| `POST /api/complaints/{id}/notes` | Complaint | Assigned staff, admin |
| `GET`, `POST /api/categories`, `/api/locations`; `PATCH .../{id}` | Complaint | Any (read), admin (write) |
| `GET /api/stats/summary`, `GET /api/stats/overdue?days=` | Complaint | Admin |
| `GET /api/notifications`, `PATCH /api/notifications/{id}/read` | Notification Lambda | Any |
| `GET /health` | Each service | ALB health checks |

## Appendix B. Repository layout

```
db/init.sql                        schema and seed data
docker-compose.yml                 local environment: Postgres, MailHog, all services
frontend/                          index.html, style.css, app.js, buildspec.yml
services/auth-service/             Express app, tests, Dockerfile, buildspec.yml
services/complaint-service/        Express app, rules.js, eventBus.js, tests, Dockerfile, buildspec.yml
services/notification-service/     notifier.js (shared), lambda.js (AWS), app.js (local), tests
infra/terraform/                   root module and 12 modules
scripts/                           aws-up.sh, aws-down.sh, demo.sh, demo-e2e.sh
tests/load/k6-load.js              load test
docs/                              this report, evidence screenshots, demo plan
```

## Appendix C. How to deploy and remove

```bash
aws configure --profile ccms
cd infra/terraform && cp backend.hcl.example backend.hcl && cp terraform.tfvars.example terraform.tfvars
terraform init -backend-config=backend.hcl
cd ../.. && scripts/aws-up.sh      # about 20 minutes; prints the CloudFront URL
scripts/demo.sh status             # tasks, queues and alarms
scripts/aws-down.sh                # remove everything except the state bucket
```

Test accounts (password `Password123!`): `student@ccms.edu`, `staff@ccms.edu`, `admin@ccms.edu`.

## Appendix D. Evidence index

Sixty-two screenshots of the live deployment, with captions, are in [EVIDENCE.md](EVIDENCE.md): the application for all three roles, the health check, CloudFront and S3, API Gateway, the network, ECS and ECR, data, events and serverless, monitoring and audit, and CI/CD. A 2-minute demo video shows a complaint going through the whole lifecycle on the live deployment.
