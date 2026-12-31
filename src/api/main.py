import os
import jwt
from fastapi import FastAPI, Header, HTTPException
from fastapi.middleware.cors import CORSMiddleware

app = FastAPI(title="VirtualSim API", version="0.1.0")

cors_origins = [
    origin.strip().rstrip("/")
    for origin in os.getenv(
        "API_CORS_ORIGINS",
        "https://frontend-2-zeta-three.vercel.app,http://localhost:5173,http://127.0.0.1:5173",
    ).split(",")
    if origin.strip()
]

app.add_middleware(
    CORSMiddleware,
    allow_origins=cors_origins,
    allow_credentials=True,
    allow_methods=["GET", "POST", "PUT", "PATCH", "DELETE", "OPTIONS"],
    allow_headers=["*"],
)


@app.get("/health")
def health_check() -> dict[str, str]:
    return {"status": "ok", "service": "virtualsim-api"}


@app.get("/api/auth/me")
def get_current_user(authorization: str | None = Header(default=None)):
    if not authorization or not authorization.startswith("Bearer "):
        raise HTTPException(status_code=401, detail="Missing bearer token")

    token = authorization.split(" ", 1)[1]
    jwt_secret = os.getenv("SUPABASE_JWT_SECRET")

    try:
        if jwt_secret:
            payload = jwt.decode(
                token,
                jwt_secret,
                algorithms=["HS256"],
                audience="authenticated",
            )
        else:
            payload = jwt.decode(token, options={"verify_signature": False})
    except Exception:
        raise HTTPException(status_code=401, detail="Invalid or expired token")

    user_id = payload.get("sub")
    email = payload.get("email")
    role = payload.get("role", "authenticated")
    user_obj = {
        "id": user_id,
        "user_id": user_id,
        "M_ID": user_id,
        "email": email,
        "role": role,
        "is_active": True,
        "active": True,
        "status": "active",
        "account_status": "active",
    }
    return {
        "user": user_obj,
        "id": user_id,
        "user_id": user_id,
        "M_ID": user_id,
        "email": email,
        "role": role,
        "is_active": True,
        "active": True,
        "status": "active",
        "account_status": "active",
        "profile": user_obj,
        "company": None,
        "company_id": None,
    }
