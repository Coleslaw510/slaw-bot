"""FastAPI app for the Slaw Bot talker (Stage 1: chat + tasks)."""

from __future__ import annotations

import logging
from contextlib import asynccontextmanager
from typing import Optional

from fastapi import FastAPI, HTTPException, Request
from fastapi.responses import HTMLResponse
from pydantic import BaseModel

from . import __version__
from .brain import Brain, describe_conversation
from .config import Config, load
from .llm import DeepInfra
from .memory import MemoryStore
from .openhands import OpenHands, OpenHandsError
from .store import Store

log = logging.getLogger("talker")


class ChatIn(BaseModel):
    message: str


class MemoryIn(BaseModel):
    content: str
class MemoryOut(BaseModel):
    content: str
class ChatOut(BaseModel):
    reply: str
    task_started: bool = False
    conversation_id: str = ""
    task_id: Optional[int] = None


class TaskOut(BaseModel):
    id: int
    title: str
    status: str
    conversation_id: str
    created_at: float


def _task_view(task: dict) -> TaskOut:
    return TaskOut(
        id=task["id"],
        title=task.get("title") or task.get("prompt", "")[:60],
        status=task.get("status", "unknown"),
        conversation_id=task.get("conversation_id") or "",
        created_at=task.get("created_at", 0.0),
    )


def build_services(config: Config) -> dict:
    """Construct the long-lived objects. Tests can call this with fakes."""
    config.ensure_dirs()
    store = Store(config.db_path)
    memory = MemoryStore(config.memory_path)
    llm = DeepInfra(config.deepinfra_api_key, config.deepinfra_base_url, config.chat_model)
    openhands = OpenHands(config.openhands_url, config.openhands_token)
    brain = Brain(llm, openhands, store, memory_provider=memory.read, memory_writer=memory)
    return {"config": config, "store": store, "memory": memory, "llm": llm, "openhands": openhands, "brain": brain}


def create_app(config: Optional[Config] = None, services: Optional[dict] = None) -> FastAPI:
    resolved = config or load()

    @asynccontextmanager
    async def lifespan(app: FastAPI):
        if services is not None:
            app.state.services = services
        else:
            app.state.services = build_services(resolved)
        try:
            yield
        finally:
            state = app.state.services
            await state["llm"].aclose()
            await state["openhands"].aclose()
            state["store"].close()

    app = FastAPI(title="Slaw Bot Talker", version=__version__, lifespan=lifespan)

    def svc(request: Request) -> dict:
        return request.app.state.services

    @app.get("/health")
    async def health(request: Request) -> dict:
        cfg: Config = svc(request)["config"]
        return {
            "ok": True,
            "version": __version__,
            "chat_model": cfg.chat_model,
            "openhands_url": cfg.openhands_url,
            "deepinfra_key_set": bool(cfg.deepinfra_api_key),
        }

    @app.get("/memory", response_model=MemoryOut)
    async def memory(request: Request) -> MemoryOut:
        return MemoryOut(content=svc(request)["memory"].read())

    @app.put("/memory", response_model=MemoryOut)
    async def update_memory(body: MemoryIn, request: Request) -> MemoryOut:
        return MemoryOut(content=svc(request)["memory"].write(body.content))

    @app.post("/chat", response_model=ChatOut)
    async def chat(body: ChatIn, request: Request) -> ChatOut:
        brain: Brain = svc(request)["brain"]
        result = await brain.turn(body.message)
        return ChatOut(
            reply=result.reply,
            task_started=result.task_started,
            conversation_id=result.conversation_id,
            task_id=result.task_id,
        )

    @app.get("/tasks", response_model=list[TaskOut])
    async def tasks(request: Request) -> list[TaskOut]:
        state = svc(request)
        store: Store = state["store"]
        openhands: OpenHands = state["openhands"]
        active = store.active_tasks()
        views: list[TaskOut] = []
        for task in active:
            try:
                task = await state["brain"].refresh_task(task)
            except OpenHandsError:
                pass
            views.append(_task_view(task))
        return views

    @app.get("/", response_class=HTMLResponse)
    async def index() -> str:
        return TEST_PAGE

    return app


TEST_PAGE = """<!doctype html>
<html lang="en"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>Slaw Talker</title>
<style>
  body{font:16px/1.5 -apple-system,system-ui,sans-serif;margin:0;background:#0a0a0c;color:#f7f7fa}
  header{padding:14px 16px;border-bottom:1px solid #222;font-weight:600}
  #log{padding:14px 16px;display:flex;flex-direction:column;gap:10px;min-height:60vh}
  .m{max-width:80%;padding:10px 13px;border-radius:16px;white-space:pre-wrap}
  .me{align-self:flex-end;background:#2a2a30}
  .bot{align-self:flex-start;background:#15151a;border:1px solid #26262c}
  form{display:flex;gap:8px;padding:12px;border-top:1px solid #222;position:sticky;bottom:0;background:#0a0a0c}
  input{flex:1;padding:12px;border-radius:12px;border:1px solid #333;background:#15151a;color:inherit;font-size:16px}
  button{padding:12px 16px;border-radius:12px;border:0;background:#f7f7fa;color:#0a0a0c;font-weight:600}
</style></head><body>
<header>Slaw Talker</header>
<div id="log"></div>
<form id="f"><input id="t" placeholder="Talk to Slaw…" autocomplete="off"><button>Send</button></form>
<script>
const log=document.getElementById('log');
function add(text,cls){const d=document.createElement('div');d.className='m '+cls;d.textContent=text;log.appendChild(d);window.scrollTo(0,document.body.scrollHeight);}
document.getElementById('f').addEventListener('submit',async e=>{
  e.preventDefault();const t=document.getElementById('t');const v=t.value.trim();if(!v)return;
  t.value='';add(v,'me');add('…','bot');const pending=log.lastChild;
  try{const r=await fetch('/chat',{method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify({message:v})});
    const j=await r.json();pending.textContent=j.reply+(j.task_started?'\\n\\n(task started)':'');}
  catch(err){pending.textContent='Error: '+err;}
});
</script></body></html>"""


app = create_app()
