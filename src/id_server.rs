pub(crate) fn select_id_server<'a>(
    candidates: impl IntoIterator<Item = &'a str>,
) -> Option<&'a str> {
    candidates
        .into_iter()
        .map(str::trim)
        .find(|host| !host.is_empty())
}

#[cfg(test)]
mod tests {
    use super::select_id_server;

    #[test]
    fn unconfigured_client_has_no_id_server() {
        assert_eq!(select_id_server(["", " ", ""]), None);
    }

    #[test]
    fn preserves_explicit_endpoint_and_priority() {
        assert_eq!(
            select_id_server(["", " node.example:1234 ", "other.example"]),
            Some("node.example:1234"),
        );
    }
}
