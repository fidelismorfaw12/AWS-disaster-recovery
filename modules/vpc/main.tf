#######################################################################################################################
# VPC Module - Production Grade
# Creates a multi-AZ VPC with public/private subnets, NAT Gateways, and proper routing.
# Used by both primary and DR regions.
#######################################################################################################################

resource "aws_vpc" "this" {
  cidr_block           = var.cidr_block
  enable_dns_support   = true
  enable_dns_hostnames = true

  tags = merge(
    var.tags,
    {
      Name = "${var.environment}-vpc"
    }
  )
}

# Public subnets - one per AZ for high availability
resource "aws_subnet" "public" {
  for_each = toset(var.availability_zones)

  vpc_id                  = aws_vpc.this.id
  cidr_block              = cidrsubnet(var.cidr_block, var.subnet_newbits, index(var.availability_zones, each.value))
  availability_zone       = each.value
  map_public_ip_on_launch = true

  tags = merge(
    var.tags,
    {
      Name = "${var.environment}-public-${each.value}"
      Tier = "public"
    }
  )
}

# Private subnets (app tier) - for compute workloads
resource "aws_subnet" "private_app" {
  for_each = toset(var.availability_zones)

  vpc_id            = aws_vpc.this.id
  cidr_block        = cidrsubnet(var.cidr_block, var.subnet_newbits, index(var.availability_zones, each.value) + length(var.availability_zones))
  availability_zone = each.value

  tags = merge(
    var.tags,
    {
      Name = "${var.environment}-private-app-${each.value}"
      Tier = "private-app"
    }
  )
}

# Private subnets (data tier) - for RDS/Aurora
resource "aws_subnet" "private_data" {
  for_each = toset(var.availability_zones)

  vpc_id            = aws_vpc.this.id
  cidr_block        = cidrsubnet(var.cidr_block, var.subnet_newbits, index(var.availability_zones, each.value) + 2 * length(var.availability_zones))
  availability_zone = each.value

  tags = merge(
    var.tags,
    {
      Name = "${var.environment}-private-data-${each.value}"
      Tier = "private-data"
    }
  )
}

# Internet Gateway for public subnets
resource "aws_internet_gateway" "this" {
  vpc_id = aws_vpc.this.id

  tags = merge(
    var.tags,
    {
      Name = "${var.environment}-igw"
    }
  )
}

# Elastic IPs for NAT Gateways (one per AZ for HA)
resource "aws_eip" "nat" {
  for_each = toset(var.availability_zones)

  domain = "vpc"

  tags = merge(
    var.tags,
    {
      Name = "${var.environment}-nat-eip-${each.value}"
    }
  )

  depends_on = [aws_internet_gateway.this]
}

# NAT Gateways - one per AZ for HA (production-grade, costly but resilient)
resource "aws_nat_gateway" "this" {
  for_each = toset(var.availability_zones)

  allocation_id = aws_eip.nat[each.value].id
  subnet_id     = aws_subnet.public[each.value].id

  tags = merge(
    var.tags,
    {
      Name = "${var.environment}-nat-${each.value}"
    }
  )

  depends_on = [aws_internet_gateway.this]
}

# Public route table
resource "aws_route_table" "public" {
  vpc_id = aws_vpc.this.id

  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.this.id
  }

  tags = merge(
    var.tags,
    {
      Name = "${var.environment}-public-rt"
    }
  )
}

resource "aws_route_table_association" "public" {
  for_each = toset(var.availability_zones)

  subnet_id      = aws_subnet.public[each.value].id
  route_table_id = aws_route_table.public.id
}

# Private route tables (one per AZ for proper NAT gateway routing)
resource "aws_route_table" "private" {
  for_each = toset(var.availability_zones)

  vpc_id = aws_vpc.this.id

  route {
    cidr_block     = "0.0.0.0/0"
    nat_gateway_id = aws_nat_gateway.this[each.value].id
  }

  tags = merge(
    var.tags,
    {
      Name = "${var.environment}-private-rt-${each.value}"
    }
  )
}

resource "aws_route_table_association" "private_app" {
  for_each = toset(var.availability_zones)

  subnet_id      = aws_subnet.private_app[each.value].id
  route_table_id = aws_route_table.private[each.value].id
}

resource "aws_route_table_association" "private_data" {
  for_each = toset(var.availability_zones)

  subnet_id      = aws_subnet.private_data[each.value].id
  route_table_id = aws_route_table.private[each.value].id
}

# VPC Flow Logs (production observability)
resource "aws_flow_log" "this" {
  iam_role_arn    = aws_iam_role.flow_log.arn
  log_destination = aws_cloudwatch_log_group.flow_log.arn
  traffic_type    = "ALL"
  vpc_id          = aws_vpc.this.id

  tags = merge(var.tags, { Name = "${var.environment}-vpc-flow-log" })
}

resource "aws_cloudwatch_log_group" "flow_log" {
  name              = "/aws/vpc/${var.environment}-flow-log"
  retention_in_days = 30

  tags = var.tags
}

resource "aws_iam_role" "flow_log" {
  name = "${var.environment}-vpc-flow-log-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Action = "sts:AssumeRole"
        Effect = "Allow"
        Principal = {
          Service = "vpc-flow-logs.amazonaws.com"
        }
      }
    ]
  })

  tags = var.tags
}

resource "aws_iam_role_policy" "flow_log" {
  name = "${var.environment}-vpc-flow-log-policy"
  role = aws_iam_role.flow_log.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Action = [
          "logs:CreateLogGroup",
          "logs:CreateLogStream",
          "logs:PutLogEvents",
          "logs:DescribeLogGroups",
          "logs:DescribeLogStreams"
        ]
        Effect   = "Allow"
        Resource = "*"
      }
    ]
  })
}
