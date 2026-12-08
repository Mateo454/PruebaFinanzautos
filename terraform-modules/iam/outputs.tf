output "execution_role_arns" {
  value = { for k, v in aws_iam_role.execution : k => v.arn }
}

output "task_role_arns" {
  value = { for k, v in aws_iam_role.task : k => v.arn }
}
