@echo off
cd /d "%~dp0"
call rebar3 compile
if errorlevel 1 (
  echo Compilation echouee. Verifiez Erlang et Rebar3.
  pause
  exit /b 1
)
echo Interface : http://127.0.0.1:8787/
start "" "http://127.0.0.1:8787/"
erl -noshell -pa _build/default/lib/kademlia/ebin -s kad_demo start
