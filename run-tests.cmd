@echo off
cd /d "%~dp0"
call rebar3 compile
if errorlevel 1 exit /b 1
call rebar3 eunit
if errorlevel 1 exit /b 1
call rebar3 ct
if errorlevel 1 exit /b 1
echo Tous les tests Erlang ont reussi.
