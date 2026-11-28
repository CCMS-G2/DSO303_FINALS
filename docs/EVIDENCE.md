# Deployment evidence

Screenshots of CCMS running on AWS (account `813238078818`, region `ap-south-1` Mumbai), taken
during the demo rehearsal on 28–29 November 2026.

- **Live app:** https://d1m8z0a1mldnmg.cloudfront.net
- **API:** https://r1oyhe2krk.execute-api.ap-south-1.amazonaws.com (all routes live under `/api/...`)

The links work only while the stack is deployed. It is removed with `scripts/aws-down.sh` to save cost.

## 1. The application

| | |
|---|---|
| ![Sign in](evidence/app-login.png) | **Sign in.** Plain HTML and JavaScript frontend served from a private S3 bucket through CloudFront (HTTPS, Origin Access Control). |
| ![Complaint detail](evidence/app-student-complaint-detail.png) | **Student: complaint with photo evidence (FR-03, FR-04, FR-06).** Photos were uploaded straight from the browser to S3 with pre-signed URLs and are shown with short-lived pre-signed links. |
| ![Notification](evidence/app-student-notification.png) | **In-app notification (FR-07).** Complaint Service → SQS → notification Lambda → RDS, asynchronously. |
| ![Admin assigns](evidence/app-admin-assign.png) | **Administrator assigns staff (FR-15).** |
| ![Assigned](evidence/app-admin-assigned.png) | **Assigned, with the status history (FR-22).** |
| ![Staff list](evidence/app-staff-assigned-list.png) | **Staff: work assigned to them (FR-09)** and a notification of the assignment (FR-13). |
| ![Start work](evidence/app-staff-start-work.png) | **Staff accepts (FR-10).** Only the assigned staff member sees this action; the server enforces it. |
| ![Resolve](evidence/app-staff-resolve.png) | **Resolution note is required (FR-12).** |
| ![Resolved](evidence/app-staff-resolved.png) | **Resolved.** |
| ![Student sees resolved](evidence/app-student-list-resolved.png) | **Student sees the new status (FR-05).** |
| ![Overview](evidence/app-admin-overview.png) | **Administrator overview (FR-17, FR-18):** counts by status and category, average resolution time, overdue list. |
| ![People](evidence/app-admin-people.png) | **User management (FR-16).** |
| ![Catalogue](evidence/app-admin-catalogue.png) | **Categories and locations (FR-20).** |
| ![Mobile](evidence/app-mobile-detail.png) | **Responsive on a 390 px phone screen (NFR-06).** |

## 2. Health check

| | |
|---|---|
| ![Status](evidence/terminal-demo-status.png) | **`scripts/demo.sh status`:** both ECS services at 2/2 tasks, both queues empty, all 10 alarms OK. |

## 3. Frontend: CloudFront and S3

| | |
|---|---|
| ![CloudFront](evidence/cloudfront-distributions.png) | **CloudFront distribution `EHNHPHKY9U6PE`** serving `d1m8z0a1mldnmg.cloudfront.net`. |
| ![Objects](evidence/s3-frontend-objects.png) | **Frontend bucket:** `index.html`, `app.js`, `style.css`, and `config.js` (written by Terraform with the API URL). |
| ![Block public access](evidence/s3-frontend-block-public-access.png) | **Block all public access: on.** |
| ![Bucket policy](evidence/s3-frontend-bucket-policy.png) | **Only this CloudFront distribution may read the bucket** (Origin Access Control). |
| ![Buckets](evidence/s3-ccms-buckets.png) | **The four CCMS buckets:** evidence photos, frontend, pipeline artifacts, Terraform state. |

## 4. API Gateway

| | |
|---|---|
| ![Routes](evidence/apigw-routes.png) | **Routes.** Taken before a later fix: `ANY /api/{proxy+}` is now `GET`, `POST` and `PATCH /api/{proxy+}`, so API Gateway answers browser CORS preflights itself. |
| ![Notifications route](evidence/apigw-route-notifications.png) | **`GET /api/notifications`** goes to Lambda. |
| ![Read route](evidence/apigw-route-notifications-read.png) | **`PATCH /api/notifications/{id}/read`.** |
| ![ALB integration](evidence/apigw-integration-alb.png) | **Service routes → VPC link → internal ALB on port 80.** |
| ![Lambda integration](evidence/apigw-integration-lambda.png) | **Notification routes → `ccms-notification-api` Lambda.** |
| ![VPC link](evidence/apigw-vpc-link.png) | **VPC link in the private app subnets of both AZs (10.0.11.0/24, 10.0.12.0/24).** |
| ![CORS](evidence/apigw-cors.png) | **CORS allows only the CloudFront origin.** |

## 5. Network

| | |
|---|---|
| ![Resource map](evidence/vpc-resource-map.png) | **VPC resource map:** 6 subnets (public, private app, private DB) across ap-south-1a and 1b, route tables, Internet Gateway, one NAT Gateway, S3 gateway endpoint. |
| ![VPC](evidence/vpc-details.png) | **`ccms-vpc`, 10.0.0.0/16.** |
| ![Security groups](evidence/vpc-security-groups.png) | **Security group chain:** VPC link → ALB → ECS → RDS; Lambda → RDS. |
| ![ALB](evidence/alb-internal.png) | **Internal Application Load Balancer** in both private app subnets, not reachable from the internet. |
| ![Target groups](evidence/alb-target-groups.png) | **Target groups:** auth (3000) and complaint (3001), health check `/health`. |

## 6. Containers: ECS and ECR

| | |
|---|---|
| ![Services](evidence/ecs-services.png) | **`ccms-cluster`:** two Fargate services, 2/2 tasks each, Container Insights on. |
| ![Auth health](evidence/ecs-auth-service-health.png) | **auth-service:** 2 healthy targets behind the ALB. |
| ![Complaint health](evidence/ecs-complaint-service-health.png) | **complaint-service:** 2 healthy targets behind the ALB. |
| ![Repositories](evidence/ecr-repositories.png) | **ECR repositories**, AES-256 encryption. |
| ![Auth images](evidence/ecr-auth-images.png) | **Images tagged with the Git commit:** `8b61ce8` from the first deploy, `caa64dc` built by CodePipeline. |
| ![Complaint images](evidence/ecr-complaint-images.png) | **Same for the Complaint Service.** |

## 7. Data

| | |
|---|---|
| ![RDS](evidence/rds-postgres.png) | **RDS PostgreSQL (db.t4g.micro)**, no internet access gateway. |
| ![Secrets](evidence/secrets-manager.png) | **Database credentials and JWT secret in Secrets Manager**, injected into the tasks at start-up. |
| ![Queues](evidence/sqs-queues.png) | **SQS event queue and dead-letter queue**, encrypted, both empty. |

## 8. Events and serverless

| | |
|---|---|
| ![DLQ](evidence/sqs-dead-letter-queue.png) | **SQS queue with a dead-letter queue after 3 receives (NFR-04).** Encrypted with SSE-SQS. |
| ![Trigger](evidence/sqs-lambda-trigger.png) | **The queue triggers the notification Lambda.** |
| ![Functions](evidence/lambda-functions.png) | **Two Lambda functions on Node.js 22:** the event consumer and the notification API. |
| ![Consumer trigger](evidence/lambda-consumer-sqs-trigger.png) | **Consumer triggered by SQS.** |
| ![Consumer VPC](evidence/lambda-consumer-vpc.png) | **Lambda in the private app subnets of both AZs**, security group with no inbound rules. |
| ![X-Ray on](evidence/lambda-consumer-xray-logging.png) | **X-Ray tracing enabled; logs to CloudWatch.** |
| ![API trigger](evidence/lambda-notification-api-trigger.png) | **API Gateway → notification API Lambda.** |

## 9. Monitoring and audit

| | |
|---|---|
| ![Dashboard](evidence/cloudwatch-dashboard-top.png) | **CCMS-Overview dashboard:** API traffic and latency, ECS CPU, running tasks, healthy targets, SQS and DLQ. |
| ![Dashboard 2](evidence/cloudwatch-dashboard-bottom.png) | **Lambda, RDS and the NotificationsSent business metric.** |
| ![Alarms](evidence/cloudwatch-alarms-ccms.png) | **10 CCMS alarms, all OK**, sending to SNS. |
| ![Scaling alarms](evidence/cloudwatch-alarms-autoscaling.png) | **ECS auto scaling alarms (target 60% CPU, 2–4 tasks).** "AlarmLow" in alarm is normal when idle at the minimum of 2 tasks. |
| ![Log groups](evidence/cloudwatch-log-groups.png) | **Log groups for every component**, 14-day retention. |
| ![Query](evidence/logs-insights-query.png) | **Logs Insights query over both services.** |
| ![Results](evidence/logs-insights-results.png) | **Structured JSON logs with request IDs (NFR-08).** |
| ![X-Ray](evidence/xray-traces.png) | **X-Ray traces of the notification Lambdas, 0 faults.** |
| ![SNS](evidence/sns-alert-subscription.png) | **Alarm emails to the team through SNS (confirmed).** |
| ![Budget](evidence/budget-ccms-monthly.png) | **AWS Budgets: USD 20/month, alert at 80% forecast (NFR-10).** |
| ![CloudTrail](evidence/cloudtrail-ecs-events.png) | **CloudTrail event history: who changed what in ECS.** |

## 10. CI/CD

| | |
|---|---|
| ![Pipelines](evidence/codepipeline-pipelines.png) | **Three pipelines, one per component**, triggered by pushes to `main` that touch their folder. |
| ![Pipeline](evidence/codepipeline-complaint-service.png) | **Source (GitHub) → Build (CodeBuild: audit, test, Docker build, push to ECR) → Deploy (ECS rolling update).** |
| ![Build log](evidence/codebuild-build-log.png) | **CodeBuild log.** |
