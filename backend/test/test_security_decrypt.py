from backend.security import decrypt_value, encrypt_value


def test_decrypt_empty_value_returns_empty() -> None:
    # Brokers without an API secret (Angel One) store "" in broker_configs.api_secret.
    assert decrypt_value("") == ""


def test_decrypt_roundtrip() -> None:
    assert decrypt_value(encrypt_value("secret")) == "secret"
