import os
import json

DEFAULT_CONFIG_PATH = os.path.join(os.path.dirname(os.path.dirname(__file__)), "config", "config.json")

def load_config(path=None):
    path = path or DEFAULT_CONFIG_PATH
    if os.path.exists(path):
        with open(path) as f:
            return json.load(f)
    return {}

def get_api_key(name, config):
    key = config.get(name, {}).get("api_key", "")
    if not key:
        key = os.environ.get(f"{name.upper()}_API_KEY", "")
    return key
