from pydantic_settings import BaseSettings


class Settings(BaseSettings):
    app_name: str = "ClinicSlot"
    database_url: str = "postgresql+psycopg://clinicslot_app:clinicslot_dev_password@192.168.77.11:5432/clinicslot"
    redis_url: str = "redis://192.168.77.11:6379/0"


settings = Settings()
