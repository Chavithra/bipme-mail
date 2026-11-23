resource "outscale_net" "mail_net" {
  ip_range = var.net_cidr

  tags {
    key   = "Name"
    value = "${var.service_name}-net"
  }
  tags {
    key   = "service.name"
    value = var.service_name
  }
  tags {
    key   = "environment"
    value = var.environment
  }
}

resource "outscale_internet_service" "mail_internet_service" {
  tags {
    key   = "Name"
    value = "${var.service_name}-igw"
  }
  tags {
    key   = "service.name"
    value = var.service_name
  }
  tags {
    key   = "environment"
    value = var.environment
  }
}

resource "outscale_internet_service_link" "mail_internet_service_link" {
  net_id              = outscale_net.mail_net.net_id
  internet_service_id = outscale_internet_service.mail_internet_service.internet_service_id
}

resource "outscale_subnet" "mail_subnet" {
  net_id         = outscale_net.mail_net.net_id
  ip_range       = var.subnet_cidr
  subregion_name = "${var.region}a"

  tags {
    key   = "Name"
    value = "${var.service_name}-subnet"
  }
  tags {
    key   = "service.name"
    value = var.service_name
  }
  tags {
    key   = "environment"
    value = var.environment
  }
}

resource "outscale_route_table" "mail_route_table" {
  net_id = outscale_net.mail_net.net_id

  tags {
    key   = "Name"
    value = "${var.service_name}-rt"
  }
  tags {
    key   = "service.name"
    value = var.service_name
  }
  tags {
    key   = "environment"
    value = var.environment
  }
}

resource "outscale_route" "mail_internet_route" {
  destination_ip_range = "0.0.0.0/0"
  gateway_id           = outscale_internet_service.mail_internet_service.internet_service_id
  route_table_id       = outscale_route_table.mail_route_table.route_table_id
}

resource "outscale_route_table_link" "mail_route_table_link" {
  subnet_id      = outscale_subnet.mail_subnet.subnet_id
  route_table_id = outscale_route_table.mail_route_table.route_table_id
}
