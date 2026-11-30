# CCMS final presentation: slides and script

About 15 minutes of talking plus the 2-minute demo video, 16 slides. Each member presents their own area, as the proposal says. The speaker for each slide is a suggestion; swap as you like.

Images are relative to `docs/`. Zoomed architecture views are in `docs/slides/`; screenshots are in `docs/evidence/`.

---

## Slide 1. Title (template title layout) · Namgay

**On the slide**
- Title: Campus Complaint Management System
- Subtitle: A cloud-native complaint handling platform on AWS · DSO303 Final Project · Group CCMS-G2
- Names: Namgay Wangchuk, Dechen Wangdra Sherpa, Dupchu Wangmo, Tashi Penjor

**Script (20 s)**
> Good morning. We are Group CCMS-G2, and our project is the Campus Complaint Management System, a cloud-native application deployed on AWS. I'll give the overview and the architecture, and each of us will then present the part we built.

---

## Slide 2. The problem and what CCMS does · Tashi

**On the slide**
- Today: complaints by phone or chat, lost or duplicated, no owner, no visibility, no data
- CCMS: every complaint gets a reference number, an owner, a status and a history
- Three roles: Student · Staff · Administrator
- Lifecycle: Submitted → Assigned → In Progress → Resolved → Closed
- Image: `evidence/app-student-complaint-detail.png`

**Script (50 s)**
> On campus, problems like a dead Wi-Fi point or a leaking tap are reported by phone or in chat groups. Reports get lost, nobody clearly owns them, and students never know if anything is happening.
> CCMS gives every complaint a reference number, an owner, a status and a full history. Students submit a complaint with photos. An administrator assigns it to a staff member, the staff member accepts it and resolves it with a note, and the student closes it. The server enforces each of these steps, so nobody can skip one.

---

## Slide 3. Architecture at a glance · Namgay

**On the slide**
- Image (full width): `architecture-diagram.png`
- Caption: ap-south-1 (Mumbai) · VPC across 2 Availability Zones · 151 resources in Terraform

**Script (70 s)**
> This is the full architecture in the Mumbai region. I'll walk through it in four parts.
> On the left are our users. The frontend is served by CloudFront from a private S3 bucket, and every API call enters through API Gateway, the only public entry point to the backend.
> In the middle is our VPC across two Availability Zones. The two microservices, Auth and Complaint, run as containers on ECS Fargate behind an internal load balancer, and the data is in RDS PostgreSQL in private subnets.
> On the right is the event-driven part: the Complaint Service publishes events to SQS, and a Lambda function turns them into notifications.
> Along the bottom is delivery and operations: GitHub, CodePipeline, CodeBuild and ECR, with CloudWatch watching everything. Every resource here, 151 in total, is defined in Terraform.

---

## Slide 4. Entry: how a request gets in · Namgay

**On the slide**
- Image left: `slides/arch-1-entry.png`
- Image right: `evidence/apigw-vpc-link.png`
- Bullets:
  - CloudFront + private S3 (Origin Access Control) for the frontend
  - API Gateway HTTP API: HTTPS, CORS limited to our CloudFront domain, throttling
  - VPC Link → internal ALB → routing by path to Auth or Complaint
  - Photos go straight from the browser to S3 with a 5-minute pre-signed URL

**Script (60 s)**
> A user's browser makes two kinds of request. The page itself comes from CloudFront, which is the only thing allowed to read our frontend bucket, through Origin Access Control.
> API calls go to API Gateway. It handles HTTPS, CORS and throttling, then passes the request through a VPC Link into our private network, where an internal load balancer routes it by path: auth and user routes to the Auth Service, complaint routes to the Complaint Service. The load balancer has no public address at all.
> Photos take a separate path. The Complaint Service hands the browser a pre-signed S3 URL that is valid for five minutes, and the browser uploads straight to the private evidence bucket, so large files never pass through our containers.

---

## Slide 5. Network and security · Namgay

**On the slide**
- Image left: `slides/arch-2-vpc.png`
- Image right: `evidence/vpc-security-groups.png`
- Table:

| Tier | AZ-a | AZ-b |
|---|---|---|
| Public | 10.0.1.0/24 | 10.0.2.0/24 |
| Private app | 10.0.11.0/24 | 10.0.12.0/24 |
| Private DB | 10.0.21.0/24 | 10.0.22.0/24 |

- Security group chain: VPC Link → ALB → ECS → RDS; Lambda → RDS
- One NAT Gateway; S3 gateway endpoint; nothing in the VPC has a public IP

**Script (60 s)**
> The VPC has three tiers of subnets in each of two Availability Zones. Only the NAT Gateway sits in a public subnet. The containers, the Lambda functions and the load balancer are in the private app subnets, and the database is in the private DB subnets.
> Security groups form a chain: only the VPC Link can reach the load balancer, only the load balancer can reach the containers, and only the containers and Lambda can reach the database on port 5432.
> We use a single NAT Gateway to save cost, which is a known trade-off, and an S3 gateway endpoint so S3 traffic stays off the NAT.

---

## Slide 6. Microservices on ECS Fargate · Namgay and Dechen

**On the slide**
- Image left: `evidence/ecs-services.png`
- Image right: `evidence/alb-target-groups.png`
- Bullets:
  - Auth Service (port 3000) and Complaint Service (3001): Node.js 22 containers
  - 2 tasks each, spread across both AZs; auto scaling to 4 at 60% CPU
  - Health checks on `/health`; deployment circuit breaker rolls back a bad release
  - Why Fargate, not EKS: no servers, and no USD 73 a month control plane for two services

**Script (60 s)**
> Our backend is two microservices split by business capability. The Auth Service handles registration, login, tokens and users. The Complaint Service handles the lifecycle, assignment, uploads and statistics.
> Each runs as two Fargate tasks, one in each Availability Zone, so losing a task or a whole zone doesn't take the app down. Auto scaling adds tasks up to four when average CPU passes 60 percent. The load balancer checks each task's health endpoint, and if a new release fails its health checks, ECS rolls it back automatically.
> We chose ECS Fargate over EKS because with only two services, a Kubernetes control plane would cost about 73 dollars a month and add a lot of operational work for no real benefit.

---

## Slide 7. Data: RDS, S3 and secrets · Dechen

**On the slide**
- Image left: `evidence/rds-postgres.png`
- Image right: `evidence/app-student-complaint-detail.png` (or `evidence/secrets-manager.png`)
- Bullets:
  - RDS PostgreSQL 16, private, encrypted; one schema per service: `auth`, `complaint`, `notification`
  - Every status change saved in one transaction with its history row (audit trail)
  - Reference numbers from a sequence: CMP-2026-000001
  - S3 evidence bucket: private, Block Public Access, JPEG/PNG up to 5 MB, max 3 photos
  - Credentials and JWT secret in Secrets Manager, injected at start-up

**Script (60 s)**
> Our data is relational. Complaints link to students, staff, categories, locations, notes and history, and the admin statistics need joins and averages, so we chose RDS PostgreSQL over DynamoDB.
> We follow database-per-service with one instance and three schemas; each service only touches its own. Every status change and its history row are written in a single transaction, which gives us a complete audit trail.
> Photos live in a private S3 bucket. The service only ever hands out short-lived signed links, and limits uploads to three JPEG or PNG images of up to 5 MB.
> Database credentials and the JWT secret are kept in Secrets Manager and injected into the containers at start-up, so they're never in our code or task definitions.

---

## Slide 8. Event-driven notifications · Dupchu

**On the slide**
- Image left: `slides/arch-3-events.png`
- Image right: `evidence/sqs-dead-letter-queue.png`
- Flow: Complaint Service → SQS `ccms-complaint-events` → consumer Lambda → RDS (in-app) + SES (email)
- Reliability:
  - The user never waits for email; the complaint is saved even if notifications fail
  - 3 retries, then the dead-letter queue, which raises an alarm
  - Idempotent: unique (event_id, user_id), because SQS delivers at least once
  - Partial batch failures: only failed messages are retried
- Notification API: API Gateway → a second Lambda

**Script (70 s)**
> Notifications are fully event-driven. Whenever a complaint is submitted, assigned or changes status, the Complaint Service publishes an event to SQS and immediately answers the user. Nobody waits for an email to be sent.
> SQS triggers our consumer Lambda, which saves an in-app notification in RDS and sends an email through SES.
> We designed this path for failure. If a message fails three times, it moves to the dead-letter queue and an alarm emails the team, so no event is ever lost. Because SQS can deliver a message more than once, each notification has a unique event ID, so duplicates are ignored. And the Lambda reports partial batch failures, so only the failed messages are retried.
> Reading notifications uses a second Lambda, called directly by API Gateway. We chose Lambda because this work is short and bursty, and it costs nothing when idle.

---

## Slide 9. CI/CD · Namgay

**On the slide**
- Image top: `slides/arch-4-delivery.png`
- Image left: `evidence/codepipeline-pipelines.png`
- Image right: `evidence/codepipeline-complaint-service.png`
- Table:

| Change under | Pipeline | Stages |
|---|---|---|
| `services/auth-service/**` | ccms-auth-service | Source → Build (audit, test, Docker, push to ECR) → Deploy (ECS rolling) |
| `services/complaint-service/**` | ccms-complaint-service | Same |
| `frontend/**` | ccms-frontend | Source → copy to S3 → CloudFront invalidation |

**Script (60 s)**
> Every merge to main deploys itself. We have three pipelines, one per component, and each has a file-path filter, so changing the frontend doesn't rebuild the services.
> For a service, CodePipeline pulls from GitHub through a CodeStar connection, so no AWS keys are stored in GitHub. CodeBuild then runs npm audit and the unit tests, builds the Docker image, tags it with the Git commit and pushes it to ECR. ECS does a rolling update that keeps full capacity, with the circuit breaker as a safety net. Because every image is tagged with its commit, we can redeploy any earlier version.

---

## Slide 10. Infrastructure as code · Namgay

**On the slide**
- Image: `evidence/terminal-demo-status.png`
- Bullets:
  - Terraform: 12 modules, 151 resources, state in a versioned S3 bucket with locking
  - `aws-up.sh`: build and push images → apply → load schema with a one-off ECS task → roll out (about 20 min)
  - `aws-down.sh`: remove everything; rebuild any time
  - Personal settings in git-ignored files, so each member can deploy to their own account

**Script (45 s)**
> None of this was clicked together in the console. The whole environment is Terraform, in twelve modules, from the network to the pipelines. One script builds the images, applies Terraform, loads the database schema with a one-off ECS task inside the VPC, and prints the URL, in about twenty minutes. Another removes it all. That's also how we kept costs low: the stack only ran when we needed it.

---

## Slide 11. Observability · Tashi

**On the slide**
- Image left: `evidence/cloudwatch-dashboard-top.png`
- Image right: `evidence/cloudwatch-alarms-ccms.png`
- Bullets:
  - CCMS-Overview dashboard: API traffic and latency, ECS CPU and tasks, queues, Lambda, RDS
  - 10 alarms → SNS email (5xx, unhealthy targets, CPU, DLQ, backlog, Lambda errors, RDS)
  - Structured JSON logs with a request ID; Logs Insights; X-Ray for the Lambdas
  - AWS Budgets: USD 20/month alert

**Script (50 s)**
> Everything reports to CloudWatch. This dashboard shows the whole system on one page: API traffic and latency, container CPU and task count, queue depth, Lambda results and database health.
> We have ten alarms, for example server errors, unhealthy targets, anything in the dead-letter queue, or a growing backlog, and each one emails the team through SNS. Our services write structured JSON logs with a request ID, so we can follow a single request across services in Logs Insights. A budget alert protects our credits.

---

## Slide 12. Testing and results · Tashi

**On the slide**
- 60 unit tests (Jest), run in every build; coverage: Auth 100%, Complaint 100%, Notification 96%
- End-to-end API test on the live deployment: full lifecycle, 409 for invalid transitions, 403 for wrong roles
- Manual tests for all three roles, including a 390 px phone screen
- Image: `evidence/app-mobile-detail.png`
- Bugs found on AWS and fixed: CORS preflight routing; Terraform rolling back pipeline deploys; large phone photos

**Script (50 s)**
> We have sixty unit tests covering the business rules: lifecycle transitions, permissions, image limits and notification handling. They run in every pipeline build, with close to 100 percent coverage.
> We also ran the whole lifecycle end to end against the live API, including checking that invalid transitions return 409 and wrong roles get 403, and tested every role in the browser, including on a phone.
> Deploying to AWS found real bugs that never appeared locally. For example, the browser's CORS preflight was being sent to the load balancer, and we fixed it by giving API Gateway explicit routes.

---

## Slide 13. Live demo · whoever presents the video

**On the slide**
- The 2-minute demo video (embed or link)
- Caption: Recorded on the live deployment · https://d1m8z0a1mldnmg.cloudfront.net

**Script (10 s, then the video)**
> Here is a short recording of the system working on AWS: a student submits a complaint with a photo, the administrator assigns it, staff resolve it, and the student is notified at each step.

---

## Slide 14. Cost per service · Namgay

**On the slide**

| Service | Price (ap-south-1) | Per month 24/7 |
|---|---|---|
| NAT Gateway + its public IP | USD 0.056/h + 0.005/h | 44.65 |
| ECS Fargate (4 × 0.25 vCPU, 0.5 GB) | 0.04256/vCPU-h + 0.004655/GB-h | 37.90 |
| Application Load Balancer | 0.0239/h + LCUs | 18.00 |
| RDS db.t4g.micro + 20 GB gp3 | about 0.021/h + 0.13/GB | 17.95 |
| CloudWatch, Secrets Manager, ECR, S3 | per GB / per secret / per alarm | about 5 |
| Lambda, SQS, API Gateway, SES, CloudFront, X-Ray, CodePipeline, CodeBuild | per request / per minute, free tiers | about 0 |
| **Total** | | **about 125 (about 4.10/day)** |

- Actually billed: about USD 3.20 for the first 21 hours, all covered by credits
- How we used it: up only for sessions, `aws-down.sh` afterwards → about USD 26/month
- Savings: Fargate not EKS (−73/month), one NAT (−41), Single-AZ RDS, smallest task size, budget alert at USD 20

**Script (60 s)**
> Here is what each service costs in Mumbai. Almost all the cost comes from five things that are billed by the hour whether anyone uses the app or not: the NAT Gateway and its IP, the Fargate tasks, the load balancer and the database. Left running all month, that is about 125 dollars, or 4 dollars a day. Our bill confirms it: about 3 dollars 20 for the first 21 hours.
> The serverless parts, Lambda, SQS, API Gateway, SES and CloudFront, cost practically nothing at our traffic, which is exactly why we used them for bursty work.
> We kept cost down by design: Fargate instead of EKS saves 73 dollars a month, one NAT Gateway instead of two saves another 41, and because everything is Terraform, we only run the stack when we need it, which brings it to about 26 dollars a month.

---

## Slide 15. Proposal vs delivered · Namgay

**On the slide**

| Proposed | Delivered | Why |
|---|---|---|
| React | Plain HTML/JS | No build step; same features |
| Prisma, Zod, pino | SQL with parameters, own validation and JSON logs | Fewer dependencies, fully tested |
| JWT RS256 | HS256, secret in Secrets Manager | Simpler for this size |
| RDS backups 7 days | 1 day | Free-plan account limit |
| Lambda pipeline | Lambdas deployed by Terraform | Lambda code rarely changed |
| (not planned) | X-Ray, frontend pipeline, photo resizing | Added during the build |

**Script (45 s)**
> We delivered every Must-have requirement, but some details changed and we want to be open about them. We used plain JavaScript instead of React, and plain SQL instead of Prisma, to cut dependencies; all the features are the same. We sign tokens with HS256 rather than RS256, and RDS backups are kept one day because of our account's limit; both are one-line changes for production. We also added things that weren't planned: X-Ray tracing, a frontend pipeline and in-browser photo resizing.

---

## Slide 16. Limitations, future work and conclusion · Namgay

**On the slide**
- Limitations: single-AZ RDS, one NAT Gateway, SES sandbox, no refresh tokens or MFA, notifications by polling
- Next: Multi-AZ RDS, RS256 or Cognito, S3 lifecycle rule for abandoned uploads, blue/green with CodeDeploy, AWS WAF
- One line: each DSO303 concept solves a real problem in CCMS
- "Thank you · Questions"

**Script (40 s)**
> To save cost, the database runs in one Availability Zone and we have one NAT Gateway; both are simple changes for production. Next we would add Multi-AZ, Cognito or RS256 tokens, and blue/green deployments.
> To conclude: CCMS turns informal complaints into a trackable process, and each concept from this module, containers, microservices, events, serverless, CI/CD, observability and security, solves a real problem in the system. Thank you. We're happy to take questions.

---

## Likely questions, with short answers

| Question | Answer |
|---|---|
| Why not EKS? | Two services don't justify about USD 73/month for the control plane plus Kubernetes operations. ECS gives scheduling, health checks, rolling deploys and scaling. A task definition is like a Pod spec; an ECS service is like a Deployment. |
| Why API Gateway in front of an ALB? | One managed public entry point with HTTPS, CORS and throttling; the ALB stays internal and unreachable from the internet. |
| What happens if the notification Lambda breaks? | Complaints are still saved. Messages retry 3 times, then go to the DLQ, and the DLQ alarm emails us. After the fix we redrive them, so nothing is lost. |
| How do you stop duplicate notifications? | Each row has a unique (event_id, user_id); a repeated delivery is ignored. |
| What if one AZ fails? | The ECS tasks in the other AZ keep serving. Weak points: RDS is Single-AZ and the one NAT Gateway is in AZ-a. |
| How are secrets handled? | Secrets Manager, injected into tasks at start-up; nothing in Git; IAM roles instead of keys; the pipeline uses a CodeStar connection. |
| How does a student only see their own complaints? | The server checks role and ownership on every request from the JWT; changing an ID in the URL returns 403. |
| How long does a deploy take? | A service pipeline takes about 6 minutes; the frontend about 1 minute; the whole stack from nothing about 20 minutes. |
| What does it cost? | About USD 4.10 a day (USD 125 a month) if left running; the NAT Gateway, Fargate, ALB and RDS are about 90% of it. We remove it between sessions, so about USD 26 a month. |
| Why is the NAT Gateway the biggest cost? | USD 0.056 an hour plus per-GB processing, whether used or not. The free S3 gateway endpoint keeps S3 traffic off it. Replacing it with interface endpoints for ECR, Secrets Manager, SQS, SES and CloudWatch would cost more (about USD 0.0115 per endpoint per AZ per hour). |
| Why GitHub but not GitHub Actions? | CodePipeline keeps CI/CD inside AWS with IAM roles, no stored keys, and native ECR and ECS integration, as planned in the proposal. |

---

## Prompt for building the slides with Claude

Attach to the chat: your template `.pptx`, this file (`PRESENTATION.md`), `architecture-diagram.png`, the four images in `docs/slides/`, and the screenshots named in this file from `docs/evidence/`. Then paste:

```
Build a PowerPoint deck (.pptx) for our DSO303 final project presentation using the attached template.

Use the template exactly:
- Slide 1 uses the template's title layout (teal background, white curved panel with the RUB and CST logos on the left). Put the title and subtitle from the plan in its placeholders.
- Every other slide uses the template's content layout (CST header bar, title placeholder, footer "A centre of excellence in science and technology enriched with GNH values"). Keep the header and footer untouched.
- Colours: teal #00566A for titles and accents, dark text #1D1D1D on white. Do not use the purple default title colour; set titles to #00566A.
- Fonts: the template's fonts. Titles 28 pt, body text no smaller than 16 pt, table text no smaller than 12 pt.

Content:
- Follow PRESENTATION.md slide by slide (16 slides). Use only the "On the slide" content on the slide itself; keep bullets short (max 6 per slide, max about 10 words each).
- Put each slide's "Script" text in that slide's speaker notes, including the speaker's name.
- Insert the images named for each slide from the attached files. Keep their aspect ratio, never crop or stretch them. Where a slide has two images, place them side by side with bullets below or to one side; give architecture images the most space.
- Slide 3 shows architecture-diagram.png as large as possible with a one-line caption.
- Slides 5, 9, 14 and 15 contain tables: build real PowerPoint tables with a teal header row and white text.
- Slide 13 is a placeholder for our demo video: a centred frame with the caption, so we can insert the video file afterwards.
- No icons, emoji or clip art, and no extra decorative shapes beyond the template.

Check before returning: every slide has a title, no text overflows its box, no image overlaps text, and the deck has exactly 16 slides. Return the .pptx file.
```
