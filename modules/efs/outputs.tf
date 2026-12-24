output "nfs_url" {
  description = "The NFS DNS name to use when attaching Kasm agents"
  value       = aws_efs_file_system.this.dns_name
}
