@echo off
setlocal
cd /d "%~dp0"
set "EXPECTED_REMOTE=https://github.com/BRIKIAchraf/Kademlia-DHT.git"

where git >nul 2>nul
if errorlevel 1 (
  echo Git est introuvable. Installez Git for Windows.
  exit /b 1
)
git rev-parse --is-inside-work-tree >nul 2>nul
if errorlevel 1 (
  echo Ce dossier n'est pas un depot Git.
  exit /b 1
)

for /f "delims=" %%B in ('git branch --show-current') do set "BRANCH=%%B"
if /I not "%BRANCH%"=="main" (
  echo Branche actuelle : %BRANCH%. Ce script attend la branche main.
  exit /b 1
)

for /f "delims=" %%R in ('git remote get-url origin 2^>nul') do set "CURRENT_REMOTE=%%R"
if not defined CURRENT_REMOTE (
  git remote add origin "%EXPECTED_REMOTE%"
  if errorlevel 1 exit /b 1
  set "CURRENT_REMOTE=%EXPECTED_REMOTE%"
)
if /I not "%CURRENT_REMOTE%"=="%EXPECTED_REMOTE%" (
  echo Le remote origin pointe vers : %CURRENT_REMOTE%
  echo Aucun changement automatique du remote n'a ete effectue.
  exit /b 1
)

for /f "delims=" %%S in ('git status --porcelain') do set "DIRTY=1"
if defined DIRTY (
  echo Des modifications locales ne sont pas commitees. Verifiez git status avant le push.
  git status --short
  exit /b 1
)

if /I "%~1"=="--check" (
  echo Depot pret pour le push. Aucun fichier n'a ete envoye a GitHub.
  git remote -v
  exit /b 0
)

git push -u origin main
if errorlevel 1 (
  echo Push echoue. Verifiez votre connexion et l'authentification GitHub.
  exit /b 1
)
echo Projet publie : https://github.com/BRIKIAchraf/Kademlia-DHT
