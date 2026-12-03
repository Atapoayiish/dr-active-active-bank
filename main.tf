terraform {
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
  }
}

provider "aws" {
  alias  = "primary"
  region = "eu-west-1"
}

provider "aws" {
  alias  = "secondary"
  region = "eu-west-2"
}

resource "aws_vpc" "primary" {
  provider   = aws.primary
  cidr_block = "10.1.0.0/16"
  tags = {
    Name = "dr-primary-vpc"
  }
}

resource "aws_vpc" "secondary" {
  provider   = aws.secondary
  cidr_block = "10.2.0.0/16"
  tags = {
    Name = "dr-secondary-vpc"
  }
}

data "aws_availability_zones" "primary" {
  provider = aws.primary
  state    = "available"
}

resource "aws_subnet" "primary_a" {
  provider          = aws.primary
  vpc_id            = aws_vpc.primary.id
  cidr_block        = "10.1.1.0/24"
  availability_zone = data.aws_availability_zones.primary.names[0]
  tags = {
    Name = "dr-primary-subnet-a"
  }
}

resource "aws_subnet" "primary_b" {
  provider          = aws.primary
  vpc_id            = aws_vpc.primary.id
  cidr_block        = "10.1.2.0/24"
  availability_zone = data.aws_availability_zones.primary.names[1]
  tags = {
    Name = "dr-primary-subnet-b"
  }
}

resource "aws_db_subnet_group" "primary" {
  provider   = aws.primary
  name       = "dr-primary-subnet-group"
  subnet_ids = [aws_subnet.primary_a.id, aws_subnet.primary_b.id]
  tags = {
    Name = "dr-primary-subnet-group"
  }
}

resource "aws_security_group" "primary_db" {
  provider    = aws.primary
  name        = "dr-primary-db-sg"
  description = "Allow MySQL from VPC"
  vpc_id      = aws_vpc.primary.id

  ingress {
    from_port   = 3306
    to_port     = 3306
    protocol    = "tcp"
    cidr_blocks = ["10.1.0.0/16"]
  }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }
}

resource "aws_db_instance" "primary" {
  provider                = aws.primary
  identifier              = "dr-primary-db"
  engine                  = "mysql"
  engine_version          = "8.0"
  instance_class          = "db.t3.micro"
  allocated_storage       = 20
  storage_type            = "gp2"
  username                = "admin"
  password                = "BankDR2026!"
  db_subnet_group_name    = aws_db_subnet_group.primary.name
  vpc_security_group_ids  = [aws_security_group.primary_db.id]
  backup_retention_period = 1
  skip_final_snapshot     = true
  publicly_accessible     = false
  multi_az                = false
}

data "aws_availability_zones" "secondary" {
  provider = aws.secondary
  state    = "available"
}

resource "aws_subnet" "secondary_a" {
  provider          = aws.secondary
  vpc_id            = aws_vpc.secondary.id
  cidr_block        = "10.2.1.0/24"
  availability_zone = data.aws_availability_zones.secondary.names[0]
  tags = {
    Name = "dr-secondary-subnet-a"
  }
}

resource "aws_subnet" "secondary_b" {
  provider          = aws.secondary
  vpc_id            = aws_vpc.secondary.id
  cidr_block        = "10.2.2.0/24"
  availability_zone = data.aws_availability_zones.secondary.names[1]
  tags = {
    Name = "dr-secondary-subnet-b"
  }
}

resource "aws_db_subnet_group" "secondary" {
  provider   = aws.secondary
  name       = "dr-secondary-subnet-group"
  subnet_ids = [aws_subnet.secondary_a.id, aws_subnet.secondary_b.id]
  tags = {
    Name = "dr-secondary-subnet-group"
  }
}

resource "aws_security_group" "secondary_db" {
  provider    = aws.secondary
  name        = "dr-secondary-db-sg"
  description = "Allow MySQL from VPC"
  vpc_id      = aws_vpc.secondary.id

  ingress {
    from_port   = 3306
    to_port     = 3306
    protocol    = "tcp"
    cidr_blocks = ["10.2.0.0/16"]
  }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }
}

resource "aws_db_instance" "secondary_replica" {
  provider               = aws.secondary
  identifier             = "dr-secondary-replica"
  instance_class         = "db.t3.micro"
  allocated_storage      = 20
  storage_type           = "gp2"
  replicate_source_db    = aws_db_instance.primary.arn
  db_subnet_group_name   = aws_db_subnet_group.secondary.name
  vpc_security_group_ids = [aws_security_group.secondary_db.id]
  skip_final_snapshot    = true
  publicly_accessible    = false
  multi_az               = false
}
