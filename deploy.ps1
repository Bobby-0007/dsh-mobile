param([Parameter(Mandatory=$true)][string]$Token,[string]$Repo="dsh-mobile")
$ErrorActionPreference="Stop"
$H=@{ Authorization="Bearer $Token"; Accept="application/vnd.github+json" }
$me = Invoke-RestMethod -Uri "https://api.github.com/user" -Headers $H
"login: " + $me.login
$body = @{ name=$Repo; private=$true; description="DSH Mobile iOS client"; auto_init=$false } | ConvertTo-Json
try {
  $r = Invoke-RestMethod -Uri "https://api.github.com/user/repos" -Method Post -Headers $H -Body $body -ContentType "application/json"
  "repo created: " + $r.html_url
  $push = $r.clone_url
} catch {
  $push = "https://github.com/$($me.login)/$Repo.git"
  "repo exists or create failed: $push"
}
$remote = $push -replace '^https://', "https://x-access-token:$Token@"
Set-Location "C:\Users\Administrator\Documents\deepseek-harness\default-workspace\ios-dsh-app"
git remote remove origin 2>$null
git remote add origin $push
git push -q $remote "HEAD:refs/heads/main" --force
"pushed"
$wf = Invoke-RestMethod -Uri "https://api.github.com/repos/$($me.login)/$Repo/actions/workflows/build.yml/dispatches" -Method Post -Headers $H -Body (@{ref="main"}|ConvertTo-Json) -ContentType "application/json"
"workflow dispatched"
"repo_url=https://github.com/$($me.login)/$Repo"
