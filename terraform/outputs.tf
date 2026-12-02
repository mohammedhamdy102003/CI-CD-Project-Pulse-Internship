output "public_ip" {
  description = "Elastic IP of the instance"
  value       = aws_eip.ci.public_ip
}

output "ssh_command" {
  description = "SSH command"
  value       = "ssh -i <key>.pem ubuntu@${aws_eip.ci.public_ip}"
}

output "jenkins_url" {
  value = "http://${aws_eip.ci.public_ip}:8080"
}

output "sonarqube_url" {
  value = "http://${aws_eip.ci.public_ip}:9000"
}