#!/usr/bin/env bash
# =============================================================================
# 阶段验收自动校验
# -----------------------------------------------------------------------------
# 用法：
#   bash scripts/verify.sh stage1
#   bash scripts/verify.sh all
#
# 依赖：bash + awk + grep（macOS 自带，无需安装任何东西）
#
# 它检什么：交付物是否齐全、datacenter.yaml 里参数是否自洽。
# 它不检什么：你会不会算、懂不懂原理 —— 那些在 acceptance 验收单里自己填。
# =============================================================================

set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CFG="$ROOT/datacenter.yaml"

PASS=0
FAIL=0
PEND=0

ok()   { printf "  \033[32m✓\033[0m %s\n" "$1"; PASS=$((PASS+1)); }
ng()   { printf "  \033[31m✗\033[0m %s\n" "$1"; FAIL=$((FAIL+1)); }
pend() { printf "  \033[33m⬜\033[0m %s\n" "$1"; PEND=$((PEND+1)); }
info() { printf "    %s\n" "$1"; }

# ---------------------------------------------------------------------------
# 从 datacenter.yaml 取值
#   用法: yaml_get <一级section> <二级sub（空字符串=不限）> <key>
# ---------------------------------------------------------------------------
yaml_get() {
  awk -v S="$1" -v T="$2" -v K="$3" '
    /^[a-zA-Z_][a-zA-Z0-9_]*:/ {
      s = $1; sub(/:.*/, "", s); t = ""
    }
    /^  [a-zA-Z_][a-zA-Z0-9_]*:/ {
      t = $1; sub(/:.*/, "", t)
    }
    {
      if (s == S && (T == "" || t == T)) {
        if (match($0, "^[[:space:]]+" K ":")) {
          line = $0
          sub(/^[[:space:]]*[^:]*:[[:space:]]*/, "", line)
          sub(/[[:space:]]*#.*/, "", line)
          gsub(/[[:space:]]/, "", line)
          print line
          exit
        }
      }
    }
  ' "$CFG"
}

# 浮点比较: near <值> <期望> <容差> <描述>
near() {
  awk -v a="$1" -v b="$2" -v tol="$3" -v d="$4" '
    BEGIN {
      if (a == "" || b == "") { printf "  \033[31m✗\033[0m %s（取值为空）\n", d; exit 1 }
      diff = a - b; if (diff < 0) diff = -diff
      if (diff <= tol) printf "  \033[32m✓\033[0m %s（%s ≈ %s）\n", d, a, b
      else             printf "  \033[31m✗\033[0m %s（%s 与期望 %s 差 %.4f）\n", d, a, b, diff
      exit (diff <= tol) ? 0 : 1
    }
  '
}

# 整数求和: sum <a> <b> <c> <d>
fsum() { awk -v a="$1" -v b="$2" -v c="$3" -v d="$4" 'BEGIN{printf "%.2f", a+b+c+d}'; }
fdiv() { awk -v a="$1" -v b="$2" 'BEGIN{ if (b==0) {print "ERR"} else printf "%.4f", a/b }'; }
fmul() { awk -v a="$1" -v b="$2" 'BEGIN{printf "%.2f", a*b}'; }

check_near() {
  local got="$1" want="$2" tol="$3" desc="$4"
  local r
  r=$(near "$got" "$want" "$tol" "$desc")
  if [[ "$r" == *"✓"* ]]; then PASS=$((PASS+1)); else FAIL=$((FAIL+1)); fi
  printf "%s\n" "$r"
}

need_file() {
  if [[ -f "$ROOT/$1" ]]; then ok "$1"; else ng "$1 缺失"; fi
}

need_code() {
  if [[ -f "$ROOT/$1" ]]; then ok "$1"; else pend "$1 待交付（本阶段代码尚未生成）"; fi
}

# ===========================================================================
# 阶段一
# ===========================================================================
stage1() {
  echo ""
  echo "══════════════════════════════════════════════════════"
  echo "  阶段一：设施认知与运维安全"
  echo "══════════════════════════════════════════════════════"
  echo ""
  echo "【1】交付物"
  need_file "datacenter.yaml"
  need_file "topology/dc-topology.md"
  need_file "safety/LOTO-挂牌上锁.md"
  need_file "safety/风险矩阵与JSA.md"
  need_file "safety/MOP-SOP-EOP三件套.md"
  need_file "docs/stage1-facility-safety.md"
  need_file "docs/glossary.md"
  need_file "acceptance/stage1-验收.md"

  echo ""
  echo "【2】IT 负载自洽性"
  local racks rden tit
  racks=$(yaml_get it_load "" racks)
  rden=$(yaml_get it_load "" rack_density_kw)
  tit=$(yaml_get it_load "" total_it_kw)
  info "机柜数 $racks / 单柜密度 ${rden}kW / 声明总负载 ${tit}kW"
  check_near "$(fmul "$racks" "$rden")" "$tit" 0.01 "机柜数 × 单柜密度 = 总 IT 负载"

  echo ""
  echo "【3】变压器"
  local tcount tper tkva
  tcount=$(yaml_get transformers "" count)
  tper=$(yaml_get transformers "" per_path)
  tkva=$(yaml_get transformers "" capacity_kva)
  info "总数 $tcount 台 / 每路 $tper 台 / 单台 ${tkva}kVA"
  check_near "$(fmul "$tper" 2)" "$tcount" 0.01 "每路台数 × 2 路 = 总台数（2N）"

  echo ""
  echo "【4】UPS 容量"
  local umods umkva upaths ups_cap
  umods=$(yaml_get ups "" modules_per_path)
  umkva=$(yaml_get ups "" module_kva)
  upaths=$(yaml_get ups "" paths)
  ups_cap=$(fmul "$umods" "$umkva")
  info "每路 $umods × ${umkva}kVA = ${ups_cap}kVA / 共 $upaths 路"
  check_near "$upaths" 2 0.01 "UPS 路数 = 2（2N）"

  echo ""
  echo "【5】柴发 70% 红线"
  local gkva ratio
  gkva=$(yaml_get generator "" capacity_kva)
  ratio=$(fdiv "$ups_cap" "$gkva")
  info "UPS 额定 ${ups_cap}kVA / 柴发 ${gkva}kVA = 带载率 ${ratio}"
  awk -v r="$ratio" 'BEGIN{
    if (r <= 0.70) { printf "  \033[32m✓\033[0m 柴发带载率 %.0f%% ≤ 70%% 红线\n", r*100; exit 0 }
    else { printf "  \033[31m✗\033[0m 柴发带载率 %.0f%% 超过 70%% 红线，会在市电中断时频率崩溃\n", r*100; exit 1 }
  }' && PASS=$((PASS+1)) || FAIL=$((FAIL+1))

  echo ""
  echo "【6】电池安装容量"
  local bstr bah bcap
  bstr=$(yaml_get ups battery strings_per_path)
  bah=$(yaml_get ups battery capacity_ah)
  bcap=$(fmul "$bstr" "$bah")
  info "每路 $bstr 串 × ${bah}Ah = ${bcap}Ah"
  awk -v c="$bcap" 'BEGIN{
    if (c >= 1000) { printf "  \033[32m✓\033[0m 安装容量 %.0fAh ≥ 1000Ah（满足 15min 后备 + Peukert + 老化）\n", c; exit 0 }
    else { printf "  \033[31m✗\033[0m 安装容量 %.0fAh 偏低，15 分钟放电率下不够\n", c; exit 1 }
  }' && PASS=$((PASS+1)) || FAIL=$((FAIL+1))

  echo ""
  echo "【7】PUE 分项自洽"
  local pit pcool ppd plight psum pue_calc pue_target
  pit=$(yaml_get pue "" it)
  pcool=$(yaml_get pue "" cooling)
  ppd=$(yaml_get pue "" power_distribution)
  plight=$(yaml_get pue "" lighting_other)
  pue_target=$(yaml_get pue "" target)
  psum=$(fsum "$pit" "$pcool" "$ppd" "$plight")
  pue_calc=$(fdiv "$psum" "$pit")
  info "IT $pit + 制冷 $pcool + 配电 $ppd + 照明 $plight = $psum kW"
  # 注意：变量必须加花括号。macOS 自带 bash 3.2 在「变量名后紧跟全角字符」时
  # 会把后续字节误并入变量名，报 "unbound variable"。加 {} 是唯一可靠的写法。
  info "PUE = ${psum} ÷ ${pit} = ${pue_calc}（目标 ${pue_target}）"
  check_near "$(awk -v a="$pue_calc" 'BEGIN{printf "%.2f", a}')" "$pue_target" 0.01 "PUE 分项之和与声明目标一致"

  echo ""
  echo "【8】配电链路损耗交叉验证"
  # IT → PDU(0.99) → UPS(0.95) → 变压器(0.985)，损耗和应约等于 power_distribution
  local loss_calc
  loss_calc=$(awk -v it="$pit" 'BEGIN{
    upsout = it/0.99
    upsin  = upsout/0.95
    trsec  = upsin/0.985
    printf "%.2f", trsec - it
  }')
  info "理论链路损耗 ${loss_calc}kW（按 UPS 95% 效率） vs 表中 ${ppd}kW"
  awk -v a="$loss_calc" -v b="$ppd" 'BEGIN{
    d = a-b; if (d<0) d=-d
    if (d <= 5) { printf "  \033[32m✓\033[0m 损耗交叉验证一致（差 %.1fkW，在 5kW 容差内）\n", d; exit 0 }
    else { printf "  \033[31m✗\033[0m 损耗差 %.1fkW 过大，检查 pue.breakdown_kw 或效率取值\n", d; exit 1 }
  }' && PASS=$((PASS+1)) || FAIL=$((FAIL+1))

  echo ""
  echo "【9】关键文档内容抽查"
  grep -q "LOTO" "$ROOT/docs/glossary.md" 2>/dev/null \
    && ok "glossary.md 含术语解释" || ng "glossary.md 内容异常"
  grep -q "PUE" "$ROOT/docs/stage1-facility-safety.md" 2>/dev/null \
    && ok "stage1 手册含 PUE 推导" || ng "stage1 手册内容异常"
  grep -q "mermaid" "$ROOT/topology/dc-topology.md" 2>/dev/null \
    && ok "拓扑图含 mermaid 代码块" || ng "拓扑图缺少 mermaid 代码块"
}

# ===========================================================================
# 阶段二
# ===========================================================================
stage2() {
  echo ""
  echo "══════════════════════════════════════════════════════"
  echo "  阶段二：供电系统 + UPS"
  echo "══════════════════════════════════════════════════════"
  echo ""
  echo "【1】交付物"
  need_code "idc/__init__.py"
  need_code "idc/power.py"
  need_code "idc/data/cable_ampacity.csv"
  need_code "idc/data/battery_discharge.csv"
  need_code "requirements.txt"
  need_code "docs/stage2-power-ups.md"
  need_file "acceptance/stage2-验收.md"

  echo ""
  echo "【2】参数基线（阶段一遗留，应保持自洽）"
  local umods umkva tons
  umods=$(yaml_get ups "" modules_per_path)
  umkva=$(yaml_get ups "" module_kva)
  tons=$(yaml_get ups "" topology)
  info "UPS: $tons / 每路 $umods × ${umkva}kVA"

  echo ""
  echo "【3】UPS 真实 N+1 校验（本阶段核心判断）"
  # 负载 816.3kVA，坏一个模块后剩 (modules_per_path-1)*module_kva，应 >= 负载
  local cap_after load_kva verdict
  cap_after=$(fmul "$((umods-1))" "$umkva")
  load_kva=$(awk 'BEGIN{printf "%.1f", 800/0.99/0.99}')
  info "单模块故障后剩 ${cap_after}kVA / 实际负载 ${load_kva}kVA"
  verdict=$(awk -v c="$cap_after" -v l="$load_kva" 'BEGIN{print (c>=l)?"TRUE_OK":"FALSE_TIGHT"}')
  if [[ "$verdict" == "TRUE_OK" ]]; then
    ok "满足真正的 N+1（单模块故障后仍能带满负载）"
  else
    printf "  \033[33m!\033[0m 属于「名义 N+1、实际 N 不足」：故障后 %.0fkVA < 负载 %.0fkVA\n" "$cap_after" "$load_kva"
    info "这是阶段一留的设计陷阱，阶段二手册应给出 4×400(真N+1) vs 3×400(降级运行) 的对比结论"
  fi

  echo ""
  echo "【4】验收单是否已填写"
  if grep -q "【答：陈建元】" "$ROOT/acceptance/stage2-验收.md" 2>/dev/null; then
    info "验收单已填姓名"
  fi
}

# ===========================================================================
# 阶段三
# ===========================================================================
stage3() {
  echo ""
  echo "══════════════════════════════════════════════════════"
  echo "  阶段三：制冷原理 + 精密空调"
  echo "══════════════════════════════════════════════════════"
  echo ""
  echo "【1】交付物"
  need_code "idc/thermal.py"
  need_code "docs/stage3-cooling.md"
  need_file "acceptance/stage3-验收.md"

  echo ""
  echo "【2】热负荷六项可复算性"
  local racks rden area envp light staff per fres fresh
  racks=$(yaml_get it_load "" racks)
  rden=$(yaml_get it_load "" rack_density_kw)
  area=$(yaml_get environment "" room_area_m2)
  envp=$(yaml_get environment "" envelope_w_per_m2)
  light=$(yaml_get environment "" lighting_w_per_m2)
  staff=$(yaml_get environment "" staff_count)
  per=$(yaml_get environment "" heat_per_person_w)
  fresh=$(yaml_get environment "" fresh_air_load_kw)
  info "IT $((racks*rden))kW / 面积 ${area}m² / 围护 ${envp}W/m² / 照明 ${light}W/m² / ${staff}人 / 新风 ${fresh}kW"
  awk -v it="$((racks*rden))" -v a="$area" -v e="$envp" -v l="$light" -v s="$staff" -v p="$per" -v f="$fresh" 'BEGIN{
    env = a*e/1000; lig = a*l/1000; ppl = s*p/1000
    tot = it + env + lig + ppl + f
    printf "    小计 %.1fkW → 加 10%% 余量 %.1fkW → %.1f RT\n", tot, tot*1.1, tot*1.1/3.517
  }'

  echo ""
  echo "【3】精密空调台数与冗余"
  local crah_n crah_kw crah_red
  crah_n=$(yaml_get cooling crah count)
  crah_kw=$(yaml_get cooling crah per_unit_kw)
  crah_red=$(yaml_get cooling crah redundancy)
  info "CRAH: $crah_n 台 × ${crah_kw}kW，冗余 $crah_red"
  awk -v n="$crah_n" -v k="$crah_kw" 'BEGIN{
    printf "    装机总冷量 %.0fkW，按 N+1 则运行 %d 台 = %.0fkW 有效\n", n*k, n-1, (n-1)*k
  }'
}

# ===========================================================================
# 阶段四
# ===========================================================================
stage4() {
  echo ""
  echo "══════════════════════════════════════════════════════"
  echo "  阶段四：弱电基础知识"
  echo "══════════════════════════════════════════════════════"
  echo ""
  echo "【1】交付物"
  need_code "idc/cabling.py"
  need_code "docs/stage4-lowvoltage.md"
  need_file "acceptance/stage4-验收.md"

  echo ""
  echo "【2】布线参数"
  local hmax b10 b100 l10 racku
  hmax=$(yaml_get low_voltage cabling horizontal_max_m)
  b10=$(yaml_get low_voltage cabling backbone_10g_max_m)
  b100=$(yaml_get low_voltage cabling backbone_100g_max_m)
  l10=$(yaml_get low_voltage cabling long_haul_10g_max_m)
  racku=$(yaml_get low_voltage cabling rack_u)
  info "水平 ${hmax}m / OM4 10G ${b10}m / OM4 100G ${b100}m / 单模 ${l10}m / 机柜 ${racku}U"
  awk -v u="$racku" 'BEGIN{ printf "    机柜内高 = %d × 44.45 = %.1f mm\n", u, u*44.45 }'
}

# ===========================================================================
# 阶段五
# ===========================================================================
stage5() {
  echo ""
  echo "══════════════════════════════════════════════════════"
  echo "  阶段五：弱电监控系统"
  echo "══════════════════════════════════════════════════════"
  echo ""
  echo "【1】交付物"
  need_code "simulator/main.py"
  need_code "simulator/scenario.py"
  need_code "monitoring/docker-compose.yml"
  need_code "monitoring/prometheus/prometheus.yml"
  need_code "monitoring/prometheus/rules/alarm.yml"
  need_code "monitoring/prometheus/rules/inhibit.yml"
  need_code "monitoring/alertmanager/alertmanager.yml"
  need_code "monitoring/grafana/dashboards/dcim.json"
  need_code "docs/stage5-monitoring.md"
  need_file "acceptance/stage5-验收.md"

  echo ""
  echo "【2】监控点位总数"
  local racks th leak smoke door cam pm ups crah total
  racks=$(yaml_get it_load "" racks)
  th=$(yaml_get low_voltage monitoring_points temp_humidity_per_rack)
  leak=$(yaml_get low_voltage monitoring_points water_leak_zones)
  smoke=$(yaml_get low_voltage monitoring_points smoke_detectors)
  door=$(yaml_get low_voltage monitoring_points access_control_doors)
  cam=$(yaml_get low_voltage monitoring_points cctv_cameras)
  pm=$(yaml_get low_voltage monitoring_points power_meters)
  ups=$(yaml_get low_voltage monitoring_points ups_snmp_targets)
  crah=$(yaml_get low_voltage monitoring_points crah_modbus_targets)
  total=$(awk -v r="$racks" -v t="$th" -v a="$leak" -v b="$smoke" -v c="$door" -v d="$cam" -v e="$pm" -v f="$ups" -v g="$crah" 'BEGIN{
    printf "%d", r*t + a + b + c + d + e + f + g
  }')
  info "温湿度 $((racks*th)) + 漏水 $leak + 烟感 $smoke + 门禁 $door + 视频 $cam + 电量仪 $pm + UPS $ups + 空调 $crah"
  info "合计 ${total} 点（动环平台授权通常按点收费）"
}

# ===========================================================================
# 入口
# ===========================================================================
if [[ ! -f "$CFG" ]]; then
  echo "错误：找不到 $CFG"
  echo "请在仓库根目录执行：bash scripts/verify.sh stage1"
  exit 1
fi

case "${1:-}" in
  stage1) stage1 ;;
  stage2) stage2 ;;
  stage3) stage3 ;;
  stage4) stage4 ;;
  stage5) stage5 ;;
  all)
    stage1; s1p=$PASS; s1f=$FAIL
    PASS=0; FAIL=0; PEND=0
    stage2; s2p=$PASS; s2f=$FAIL
    PASS=0; FAIL=0; PEND=0
    stage3; s3p=$PASS; s3f=$FAIL
    PASS=0; FAIL=0; PEND=0
    stage4; s4p=$PASS; s4f=$FAIL
    PASS=0; FAIL=0; PEND=0
    stage5; s5p=$PASS; s5f=$FAIL
    echo ""
    echo "══════════════════════════════════════════════════════"
    printf "  汇总：阶段一 %d✓/%d✗　阶段二 %d✓/%d✗　阶段三 %d✓/%d✗　阶段四 %d✓/%d✗　阶段五 %d✓/%d✗\n" \
      "$s1p" "$s1f" "$s2p" "$s2f" "$s3p" "$s3f" "$s4p" "$s4f" "$s5p" "$s5f"
    echo "══════════════════════════════════════════════════════"
    exit 0
    ;;
  *)
    echo "用法：bash scripts/verify.sh {stage1|stage2|stage3|stage4|stage5|all}"
    exit 1
    ;;
esac

echo ""
echo "──────────────────────────────────────────────────────"
if [[ $FAIL -eq 0 && $PEND -eq 0 ]]; then
  printf "  \033[32m通过\033[0m：%d 项全绿，阶段校验完成\n" "$PASS"
  echo "──────────────────────────────────────────────────────"
  exit 0
elif [[ $FAIL -eq 0 ]]; then
  printf "  \033[33m结构通过\033[0m：%d 项全绿，另有 %d 项代码待交付\n" "$PASS" "$PEND"
  echo "──────────────────────────────────────────────────────"
  exit 0
else
  printf "  \033[31m未通过\033[0m：%d 项通过，%d 项失败，%d 项待交付\n" "$PASS" "$FAIL" "$PEND"
  echo "──────────────────────────────────────────────────────"
  exit 1
fi
