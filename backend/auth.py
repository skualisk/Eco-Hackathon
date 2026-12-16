"""Role-based login used by main.py.

Roles: "corporate" (view only) and "employee" (view and repair).
Passwords come from LEAK_CORPORATE_PASSWORD and LEAK_EMPLOYEE_PASSWORD.
If one is not set, an easy-to-remember default is used (see DEFAULT_PASSWORDS).
Sessions live in memory, so everyone signs in again after a restart.
"""
import os
import secrets
import time

from fastapi import APIRouter, Depends, HTTPException, Request
from pydantic import BaseModel, Field

SESSION_SECONDS = 12 * 60 * 60
PUBLIC_PATHS = {"/", "/login"}


# Easy-to-remember defaults. Set the environment variables to override them.
DEFAULT_PASSWORDS = {
    "corporate": "corporate123",
    "employee": "employee123",
}


def _password(role: str) -> str:
    name = f"LEAK_{role.upper()}_PASSWORD"
    value = os.environ.get(name)
    if not value:
        value = DEFAULT_PASSWORDS[role]
        print(f"{name} not set. Using default {role} password: {value}", flush=True)
    return value


PASSWORDS = {role: _password(role) for role in ("corporate", "employee")}
_sessions: dict = {}  # token -> {"name", "role", "expires"}

router = APIRouter()


class LoginRequest(BaseModel):
    role: str
    name: str = Field(min_length=1, max_length=50)
    password: str


@router.post("/login")
def login(req: LoginRequest):
    expected = PASSWORDS.get(req.role)
    if expected is None or not secrets.compare_digest(req.password.encode(), expected.encode()):
        time.sleep(0.5)  # slows down password guessing
        raise HTTPException(401, "Wrong role or password")
    name = req.name.strip()
    if not name:
        raise HTTPException(422, "Name is required")
    token = secrets.token_urlsafe(32)
    _sessions[token] = {"name": name, "role": req.role,
                        "expires": time.time() + SESSION_SECONDS}
    return {"token": token, "role": req.role, "name": name}


def require_user(request: Request):
    if request.url.path in PUBLIC_PATHS:
        return None
    scheme, _, token = request.headers.get("Authorization", "").partition(" ")
    user = _sessions.get(token) if scheme.lower() == "bearer" else None
    if user is None or user["expires"] < time.time():
        raise HTTPException(401, "Please sign in")
    return user


def require_employee(user: dict = Depends(require_user)):
    if user["role"] != "employee":
        raise HTTPException(403, "Only employees can do this")
    return user
