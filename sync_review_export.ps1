<#
.SYNOPSIS
  把当前源码同步成「审阅快照」仓库（review-export），并可选推送。

.DESCRIPTION
  - src\            → review-export\src\
  - tools\npc_models\*.lua → review-export\content-tools\
  - 指定 md 文档     → review-export\docs\
  - README.md 不覆盖（手工维护）
  然后 git add/commit。带 -Push 时再 push。

.EXAMPLE
  pwsh -File tools\sync_review_export.ps1
  pwsh -File tools\sync_review_export.ps1 -Push
#>
param(
  [switch]$Push,
  [string]$Message = ""
)

$ErrorActionPreference = "Stop"
$root = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)
$out = Join-Path $root "review-export"

if (-not (Test-Path $out)) {
  throw "review-export 不存在：$out"
}

# --- 1. 同步 src ---
$dstSrc = Join-Path $out "src"
if (Test-Path $dstSrc) { Remove-Item $dstSrc -Recurse -Force }
Copy-Item (Join-Path $root "src") -Destination $dstSrc -Recurse

# --- 2. 同步内容生成器 ---
$dstTools = Join-Path $out "content-tools"
if (Test-Path $dstTools) { Remove-Item $dstTools -Recurse -Force }
New-Item -ItemType Directory -Path $dstTools | Out-Null
$npcDir = Join-Path $root "tools\npc_models"
if (Test-Path $npcDir) {
  Get-ChildItem $npcDir -Filter *.lua | Copy-Item -Destination $dstTools
}

# --- 3. 同步文档 ---
$dstDocs = Join-Path $out "docs"
if (-not (Test-Path $dstDocs)) { New-Item -ItemType Directory -Path $dstDocs | Out-Null }
$docs = @(
  "AGENTS.md",
  "BidBlox-第9轮任务流-V2.md",
  "BidBlox-内容审查报告.md",
  "BidBlox-第9轮提问答复.md",
  "BidBlox-全量审计报告-2026-10-22.md",
  "BidBlox-第8轮进度与待办.md",
  "BidBlox-角色技能与定价设计.md",
  "BidBlox-GLM-内容审查提示词.md",
  "BidBlox-最终交接文档.md",
  "BidBlox-Blender-MCP使用交接.md"
)
foreach ($f in $docs) {
  $p = Join-Path $root $f
  if (Test-Path $p) { Copy-Item $p -Destination $dstDocs -Force }
}

# --- 4. 提交 ---
Push-Location $out
try {
  git add -A
  $diff = git status --porcelain
  if (-not $diff) {
    Write-Output "no changes to commit"
  } else {
    if (-not $Message) {
      $Message = "sync: " + (Get-Date -Format "yyyy-MM-dd HH:mm")
    }
    git -c user.name=agent -c user.email=agent@local commit -q -m $Message
    Write-Output ("committed: " + $Message)
  }

  # --- 5. 推送 ---
  if ($Push) {
    $remote = git remote get-url origin 2>$null
    if (-not $remote) {
      Write-Output "跳过推送：还没设置 origin（先跑一次 git remote add origin <url>）"
    } else {
      # 注意：沙箱里 credential helper 不可用（GCM 起不来），直接 push 会失败。
      # 用一次性 token URL 推送后，记得把 origin 换回干净 URL（见最终交接文档 10.3）。
      $pushOut = & git push -u origin main 2>&1
      $pushOk = ($LASTEXITCODE -eq 0)
      $pushOut | ForEach-Object { $_ }
      if ($pushOk) {
        Write-Output "pushed to $remote"
      } else {
        Write-Output "推送失败（credential helper 在沙箱内不可用）—— 改用一次性 token URL，见最终交接文档 10.3"
        exit 1
      }
    }
  } else {
    Write-Output "（未推送，加 -Push 才会 push）"
  }
}
finally {
  Pop-Location
}

