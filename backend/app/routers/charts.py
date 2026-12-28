from datetime import date
from typing import Annotated

from fastapi import APIRouter, HTTPException, Query, status

from app.deps import CurrentUser, DbSession
from app.models import Repo, User
from app.schemas import (
    DashboardOut,
    DayCount,
    DayTrafficOut,
    PageOut,
    ReferrerOut,
    RowId,
    TrafficDayOut,
    TrafficOut,
)
from app.services import charts, repos

router = APIRouter(tags=["charts"])


@router.get("/dashboard/summary")
def get_dashboard(user: CurrentUser, db: DbSession) -> DashboardOut:
    return charts.dashboard(db, user)


@router.get("/dashboard/traffic/{day}")
def get_day_traffic(day: date, user: CurrentUser, db: DbSession) -> DayTrafficOut:
    return DayTrafficOut(date=day, repos=charts.day_traffic(db, user, day))


@router.get("/followers/history")
def get_follower_history(user: CurrentUser, db: DbSession) -> list[DayCount]:
    return [DayCount.model_validate(row) for row in charts.follower_history(db, user)]


@router.get("/repos/{repo_id}/stars/history")
def get_star_history(repo_id: RowId, user: CurrentUser, db: DbSession) -> list[DayCount]:
    return charts.star_history(db, _own_repo(db, user, repo_id))


@router.get("/repos/{repo_id}/traffic")
def get_traffic(
    repo_id: RowId,
    user: CurrentUser,
    db: DbSession,
    first: Annotated[date | None, Query(alias="from")] = None,
    last: Annotated[date | None, Query(alias="to")] = None,
) -> TrafficOut:
    if first and last and first > last:
        raise HTTPException(status.HTTP_422_UNPROCESSABLE_CONTENT, "'from' must not be after 'to'")
    repo = _own_repo(db, user, repo_id)
    days, referrers, pages = charts.traffic_history(db, repo, first, last)
    return TrafficOut(
        days=[TrafficDayOut.model_validate(day) for day in days],
        referrers_date=referrers[0].date if referrers else None,
        referrers=[ReferrerOut.model_validate(item) for item in referrers],
        pages_date=pages[0].date if pages else None,
        pages=[PageOut.model_validate(item) for item in pages],
    )


def _own_repo(db: DbSession, user: User, repo_id: int) -> Repo:
    repo = repos.get_repo(db, user, repo_id)
    if repo is None:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Repo not found")
    return repo
