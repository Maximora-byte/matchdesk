use std::net::{Ipv6Addr, SocketAddrV6};

pub(crate) fn ipv6_endpoint(peer: &str, default_port: u16) -> Option<SocketAddrV6> {
    if peer.contains('%') {
        return None;
    }
    if let Ok(endpoint) = peer.parse::<SocketAddrV6>() {
        return (endpoint.port() != 0).then_some(endpoint);
    }
    let ip = peer
        .strip_prefix('[')
        .and_then(|host| host.strip_suffix(']'))
        .unwrap_or(peer)
        .parse::<Ipv6Addr>()
        .ok()?;
    Some(SocketAddrV6::new(ip, default_port, 0, 0))
}

#[cfg(test)]
mod tests {
    use super::ipv6_endpoint;
    use std::net::{Ipv6Addr, SocketAddrV6};

    #[test]
    fn native_ipv6_forms_use_the_default_direct_port() {
        for (input, ip) in [
            ("::1", Ipv6Addr::LOCALHOST),
            ("[::1]", Ipv6Addr::LOCALHOST),
            ("fd00::", "fd00::".parse().unwrap()),
            (
                "::ffff:192.168.1.20",
                "::ffff:192.168.1.20".parse().unwrap(),
            ),
        ] {
            assert_eq!(
                ipv6_endpoint(input, 21118),
                Some(SocketAddrV6::new(ip, 21118, 0, 0)),
                "{input}"
            );
        }
    }

    #[test]
    fn brackets_keep_the_explicit_port_and_invalid_peers_do_not_match() {
        assert_eq!(
            ipv6_endpoint("[::1]:25003", 21118),
            Some(SocketAddrV6::new(Ipv6Addr::LOCALHOST, 25003, 0, 0))
        );
        for invalid in [
            "alice",
            "office.local:25002",
            "[::1]:65536",
            "[::1]:0",
            "1:2:3",
        ] {
            assert!(ipv6_endpoint(invalid, 21118).is_none(), "{invalid}");
        }
    }
}
