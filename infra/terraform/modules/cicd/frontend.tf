# Frontend pipeline (proposal, Section 18): a push to main that changes
# frontend/** checks the JavaScript, copies the files to the frontend bucket
# and invalidates the CloudFront cache.
#
# config.js is NOT published here: Terraform generates it with the API URL,
# and the repository copy (empty, for local development) must never replace it.

resource "aws_cloudwatch_log_group" "frontend_build" {
  name              = "/aws/codebuild/${var.project}-frontend"
  retention_in_days = 14
}

resource "aws_iam_role_policy" "codebuild_frontend" {
  name = "publish-frontend"
  role = aws_iam_role.codebuild.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid      = "WriteFrontendBucket"
        Effect   = "Allow"
        Action   = ["s3:PutObject"]
        Resource = "arn:aws:s3:::${var.frontend.bucket_name}/*"
      },
      {
        Sid      = "InvalidateCdn"
        Effect   = "Allow"
        Action   = ["cloudfront:CreateInvalidation"]
        Resource = "arn:aws:cloudfront::${local.account}:distribution/${var.frontend.distribution_id}"
      },
    ]
  })
}

resource "aws_codebuild_project" "frontend" {
  name          = "${var.project}-frontend"
  description   = "Check and publish the frontend to S3 and CloudFront"
  service_role  = aws_iam_role.codebuild.arn
  build_timeout = 10

  source {
    type      = "CODEPIPELINE"
    buildspec = "frontend/buildspec.yml"
  }

  artifacts {
    type = "CODEPIPELINE"
  }

  environment {
    compute_type = "BUILD_GENERAL1_SMALL"
    image        = "aws/codebuild/amazonlinux-x86_64-standard:5.0"
    type         = "LINUX_CONTAINER"

    environment_variable {
      name  = "FRONTEND_BUCKET"
      value = var.frontend.bucket_name
    }
    environment_variable {
      name  = "DISTRIBUTION_ID"
      value = var.frontend.distribution_id
    }
  }

  logs_config {
    cloudwatch_logs {
      group_name = aws_cloudwatch_log_group.frontend_build.name
    }
  }
}

resource "aws_iam_role_policy" "pipeline_frontend" {
  name = "run-frontend-build"
  role = aws_iam_role.pipeline.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Sid      = "BuildFrontend"
      Effect   = "Allow"
      Action   = ["codebuild:StartBuild", "codebuild:BatchGetBuilds"]
      Resource = aws_codebuild_project.frontend.arn
    }]
  })
}

resource "aws_codepipeline" "frontend" {
  name          = "${var.project}-frontend"
  role_arn      = aws_iam_role.pipeline.arn
  pipeline_type = "V2"

  artifact_store {
    location = aws_s3_bucket.artifacts.bucket
    type     = "S3"
  }

  trigger {
    provider_type = "CodeStarSourceConnection"
    git_configuration {
      source_action_name = "Source"
      push {
        branches {
          includes = [var.branch]
        }
        file_paths {
          includes = ["frontend/**"]
        }
      }
    }
  }

  stage {
    name = "Source"
    action {
      name             = "Source"
      category         = "Source"
      owner            = "AWS"
      provider         = "CodeStarSourceConnection"
      version          = "1"
      output_artifacts = ["source"]
      configuration = {
        ConnectionArn    = aws_codestarconnections_connection.github.arn
        FullRepositoryId = var.github_repository
        BranchName       = var.branch
        DetectChanges    = "false"
      }
    }
  }

  stage {
    name = "Deploy"
    action {
      name            = "PublishToS3"
      category        = "Build"
      owner           = "AWS"
      provider        = "CodeBuild"
      version         = "1"
      input_artifacts = ["source"]
      configuration = {
        ProjectName = aws_codebuild_project.frontend.name
      }
    }
  }

  depends_on = [aws_iam_role_policy.pipeline_frontend]
}
