#!/bin/bash

# Setup script for EC2 Information Extractor
# This script installs prerequisites and configures the environment

set -e

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m'

log_info() {
    echo -e "${GREEN}[INFO]${NC} $1"
}

log_error() {
    echo -e "${RED}[ERROR]${NC} $1"
}

log_warn() {
    echo -e "${YELLOW}[WARN]${NC} $1"
}

log_info "Starting setup for EC2 Information Extractor..."

# Detect OS
if [ -f /etc/os-release ]; then
    . /etc/os-release
    OS=$ID
else
    log_error "Cannot detect OS"
    exit 1
fi

log_info "Detected OS: $OS"

# Install jq
log_info "Installing jq..."
if command -v jq &> /dev/null; then
    log_info "jq is already installed"
else
    case $OS in
        amzn|rhel|centos|fedora)
            sudo yum install jq -y
            ;;
        ubuntu|debian)
            sudo apt-get update
            sudo apt-get install jq -y
            ;;
        *)
            log_error "Unsupported OS for automatic installation"
            log_info "Please install jq manually"
            exit 1
            ;;
    esac
    log_info "jq installed successfully"
fi

# Check AWS CLI
log_info "Checking AWS CLI..."
if command -v aws &> /dev/null; then
    aws_version=$(aws --version)
    log_info "AWS CLI is already installed: $aws_version"
else
    log_warn "AWS CLI is not installed"
    log_info "Installing AWS CLI v2..."
    
    cd /tmp
    curl "https://awscli.amazonaws.com/awscli-exe-linux-x86_64.zip" -o "awscliv2.zip"
    unzip -q awscliv2.zip
    sudo ./aws/install
    rm -rf aws awscliv2.zip
    
    log_info "AWS CLI installed successfully"
fi

# Make script executable
log_info "Setting execute permissions..."
chmod +x extract_ec2_info.sh

log_info "Setup completed successfully!"
log_info ""
log_info "Next steps:"
log_info "1. Configure AWS profiles for your accounts:"
log_info "   aws configure --profile your-profile-name"
log_info ""
log_info "2. Edit config.json with your account details"
log_info ""
log_info "3. Run the extraction script:"
log_info "   ./extract_ec2_info.sh"
