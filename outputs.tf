output "app_url" {
  description = "HTTPS URL to access copyparty and the WebDAV share (managed cert on *.azurecontainerapps.io)"
  value       = local.site_url
}

output "admin_login" {
  description = "Login credentials (URL and password)"
  sensitive   = true
  value = {
    url      = local.site_url
    username = "admin"
    password = random_password.admin.result
  }
}

output "consumer_login" {
  description = "Consumer login credentials"
  sensitive   = true
  value = {
    url      = local.site_url
    username = "consumer"
    password = random_password.consumer.result
  }
}
