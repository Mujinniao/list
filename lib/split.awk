function find_anchor(s,   i, c, L) {
  L = length(s)
  for (i = 1; i <= L; i++) {
    c = substr(s, i, 1)
    if (c == "^" || c == "$" || c == "/" || c == "|") return i
  }
  return 0
}
# 解析 || 起始文本：全局 A_anchor / A_tail
function parse_net(s,   rest, p) {
  rest = substr(s, 3)
  p = find_anchor(rest)
  if (p) { A_anchor = substr(rest, 1, p - 1); A_tail = substr(rest, p) }
  else   { A_anchor = rest; A_tail = "" }
}
function has_mod(t, name,   m, arr, n, i) {
  if (t !~ /^\^?\$/) return 0
  sub(/^\^?\$/, "", t)
  n = split(t, arr, ",")
  for (i = 1; i <= n; i++) if (arr[i] == name) return 1
  return 0
}
function valid_domain(d,   arr, n, i, lab) {
  if (length(d) > 253) return 0
  if (d !~ /^[a-z0-9.-]+$/) return 0
  if (d ~ /\.\./ || d ~ /^\./ || d ~ /\.$/) return 0
  if (d ~ /^[0-9.]+$/) return 0
  n = split(d, arr, ".")
  if (n < 2) return 0
  if (arr[n] ~ /^[0-9]+$/) return 0
  for (i = 1; i <= n; i++) {
    lab = arr[i]
    if (length(lab) < 1 || length(lab) > 63) return 0
    if (lab ~ /^-/ || lab ~ /-$/) return 0
  }
  return 1
}
# 提取 badfilter 目标：有则 BT=目标 返回 1
function bf_target(t,   seg, base, arr, n, k, out, found) {
  if (!match(t, /\$[^$]*badfilter[^$]*$/)) return 0
  seg = substr(t, RSTART + 1)
  n = split(seg, arr, ",")
  found = 0
  out = ""
  for (k = 1; k <= n; k++) {
    if (arr[k] == "badfilter") { found = 1; continue }
    out = (out == "" ? arr[k] : out "," arr[k])
  }
  if (!found) return 0
  base = substr(t, 1, RSTART - 1)
  BT = (out == "") ? base : base "$" out
  return 1
}
# 化妆例外（全局或域名作用域）-> 对应拦截形式；非化妆例外返回 ""
function cos_block(s,   k) {
  k = s
  if (sub(/#@\$\^/, "##^", k)) return k
  if (sub(/#@\$#/, "#$#", k))  return k
  if (sub(/#@%#/, "#%#", k))   return k
  if (sub(/#@\?#/, "#?#", k))  return k
  if (sub(/#@#/, "##", k))     return k
  return ""
}
{
  lines[NR] = $0
}
END {
  n = NR

  # ---- a. 收集例外 ----
  for (i = 1; i <= n; i++) {
    r = lines[i]
    # 仅对行首全局 `#@` 例外做精确对消；域名作用域 `#@`（如 example.com#@#.ad）
    # 原样保留到 modify.txt，交由 uBO 处理——若在此丢弃，遇到更宽的全局规则会误伤白名单。
    if (substr(r, 1, 2) == "#@") {
      k = cos_block(r)
      if (k != "") cos_exc[k] = 1
      else         cos_exc[r] = 1
      cos_exc_line[r] = 1
      cos_n++
      continue
    }
    if (substr(r, 1, 2) != "@@") continue
    body = substr(r, 3)
    # badfilter 例外 -> 稍后从例外集移除（本身不作为普通例外输出）
    if (bf_target(body)) { is_bfexc[r] = 1; bfexc[++n_bfexc] = BT; continue }
    if (substr(body, 1, 2) == "||") {
      parse_net(body)
      anc = A_anchor; tail = A_tail
      wild = 0
      if (substr(anc, 1, 2) == "*.") { wild = 1; anc = substr(anc, 3) }
      is_dom = 0; is_imp = 0
      if (tail == "^") is_dom = 1
      else if (tail ~ /^\^\$/) {
        m = substr(tail, 3)
        mn = split(m, marr, ",")
        ok = (mn >= 1)
        for (j = 1; j <= mn; j++) if (marr[j] != "important") ok = 0
        if (ok) { is_dom = 1; is_imp = 1 }
      }
      # 例外锚点必须是合法域名（与拦截侧同一校验）；域名类但非法则丢弃，
      # 既不写进 domain.txt 破坏下游契约，也不作为无关例外塞进 modify。
      if (is_dom) {
        if (anc != "" && valid_domain(anc)) {
          if (wild) {
            # 通配例外 *.d 只覆盖 d 的严格子域、不覆盖 d 本身：
            # 不用于删除拦截（删父/根会过度放行），只作为残余例外保留。
            exc_wild[anc] = 1
            if (is_imp) exc_wild_imp[anc] = 1
          } else {
            if (anc in exc_dom) { if (is_imp) exc_dom[anc] = "important" }
            else exc_dom[anc] = is_imp ? "important" : "normal"
          }
          exc_key[anc] = 1
          exc_text[anc] = r
          exc_line_key[r] = anc
          exc_n++
          continue
        }
        bad_exc[r] = 1
        continue
      }
    }
    exc_exact[body] = 1
    exact_n++
  }
  # 应用 badfilter 例外
  for (b = 1; b <= n_bfexc; b++) {
    t = bfexc[b]
    if (t in exc_exact) { delete exc_exact[t]; exact_n-- }
    if (substr(t, 1, 2) == "||") {
      parse_net(t)
      anc = A_anchor
      wild = 0
      if (substr(anc, 1, 2) == "*.") { wild = 1; anc = substr(anc, 3) }
      if (wild) {
        delete exc_wild[anc]; delete exc_wild_imp[anc]
      } else if (anc in exc_dom) {
        delete exc_dom[anc]; delete exc_text[anc]; exc_n--
      }
      delete exc_key[anc]
    }
    bfex_n++
  }

  # ---- b. badfilter 拦截侧 ----
  for (i = 1; i <= n; i++) {
    r = lines[i]
    if (substr(r, 1, 2) == "@@") continue
    if (r in cos_exc_line) continue
    if (bf_target(r)) { bf_block[BT] = 1; is_bf[i] = 1; bf_n++ }
  }

  # ---- c. 拦截规则删除判定 ----
  for (i = 1; i <= n; i++) {
    r = lines[i]
    if (substr(r, 1, 2) == "@@") continue
    if (r in cos_exc_line) continue
    if (is_bf[i])        { drop_bf++;    keep[i] = 0; continue }
    if (r in bf_block)   { drop_bft++;   keep[i] = 0; continue }
    if (r in exc_exact)  { consumed_exact[r] = 1; drop_exact++; keep[i] = 0; continue }
    if (r in cos_exc)    { drop_cos++;   keep[i] = 0; continue }
    if (substr(r, 1, 2) == "||") {
      parse_net(r)
      anc = A_anchor; tail = A_tail
      if (substr(anc, 1, 2) == "*.") anc = substr(anc, 3)
      rimp = has_mod(tail, "important")
      d = anc; dropped = 0; mnorm = 0
      while (d != "") {
        if (d in exc_dom) {
          if (exc_dom[d] == "important") { dropped = 1; break }
          mnorm = 1
        }
        if (index(d, ".") == 0) break
        d = substr(d, index(d, ".") + 1)
      }
      if (!dropped && mnorm && !rimp) dropped = 1
      if (dropped) { drop_suf++; keep[i] = 0; continue }
      keep[i] = 1
      # 幸存锚点记录
      pure = (r ~ /^\|\|[a-z0-9.-]+\^$/)
      if (pure && valid_domain(substr(r, 3, length(r) - 3))) {
        anch_pure[anc] = 1
        pure_line[anc] = 1
        pure_cand++
      } else {
        anch_mod[anc] = 1
        if (pure) routed_invalid++
      }
      if (rimp) anch_imp[anc] = 1
      if (r ~ /^\|\|[a-z0-9.-]+\^\$important$/) {
        if (valid_domain(substr(r, 3, length(r) - 13))) { anch_pure[anc] = 1; extract_cand[anc] = 1 }
        anch_mod[anc] = 1
        anch_imp[anc] = 1
      } else if (!pure) {
        # 带修饰符规则的 important 标记已在上方 rimp 记录
      }
    } else {
      keep[i] = 1
    }
  }

  # ---- e. 父域包含消减 ----
  for (d in anch_pure) snap[d] = 1
  for (d in snap) {
    dd = d
    while (index(dd, ".") != 0) {
      dd = substr(dd, index(dd, ".") + 1)
      if (dd in snap) { delete anch_pure[d]; subsumed++; break }
    }
  }

  # ---- d. 残余例外检测 ----
  for (e in exc_key) {
    is_wild = (e in exc_wild)
    e_imp = (e in exc_wild_imp) || (e in exc_dom && exc_dom[e] == "important")
    if (!e_imp && (e in anch_imp)) { exc_drop++; continue }
    rw = 0; rm = 0; lost = 0
    # 通配例外 *.e 不覆盖 e 本身，需单独判断 e 是否仍被拦
    if (is_wild) {
      if (e in anch_pure) rw = 1
      if (e in anch_mod)  rm = 1
    }
    d = e
    while (index(d, ".") != 0) {
      d = substr(d, index(d, ".") + 1)
      if (!e_imp && (d in anch_imp)) { lost = 1; break }
      if (d in anch_pure) rw = 1
      if (d in anch_mod)  rm = 1
    }
    if (lost)        { exc_drop++; continue }
    if (rw || rm)    { emit_w[e] = rw; emit_m[e] = rm; residual++ }
    else             { exc_drop++ }
  }

  # ---- 输出（按输入序，天然有序）----
  for (i = 1; i <= n; i++) {
    r = lines[i]
    if (substr(r, 1, 2) == "@@") {
      if (r in is_bfexc) continue
      if (r in bad_exc)  continue
      key = (r in exc_line_key) ? exc_line_key[r] : ""
      if (key != "") {
        if (key in emit_w) {
          if (emit_w[key]) { print r > domainf; dom_out++ }
          if (emit_m[key]) { print r > modifyf; mod_out++ }
        }
      } else {
        # 非域名例外（路径/正则/$document/$client/$denyallow 等）uBO 可理解，
        # 原样保留到 modify.txt（进而 adall）；已被精确对消拦截的除外。
        if (!(substr(r, 3) in consumed_exact)) { print r > modifyf; mod_out++ }
      }
      continue
    }
    if (r in cos_exc_line) continue
    if (!keep[i]) continue
    if (substr(r, 1, 2) == "||" && r ~ /^\|\|[a-z0-9.-]+\^$/) {
      anc = substr(r, 3, length(r) - 3)
      if (anc in anch_pure) {
        if (anc in pure_line) { print r > domainf; dom_out++; continue }
      }
      # 纯域被消减 -> 丢弃
      if (anc in pure_line) continue
    }
    print r > modifyf; mod_out++
    # $important 双写提取
    if (r ~ /^\|\|[a-z0-9.-]+\^\$important$/) {
      anc = substr(r, 3, length(r) - 13)
      if ((anc in anch_pure) && !(anc in pure_line) && !(anc in extracted)) {
        print "||" anc "^" > domainf
        extracted[anc] = 1
        extract_out++
      }
    }
  }

  printf "[stats] whitelist: exc_domain=%d exc_exact=%d exc_cosmetic=%d bf_exc=%d bf_rule=%d\n", exc_n, exact_n, cos_n, n_bfexc, bf_n > "/dev/stderr"
  printf "[stats] deleted: exact=%d cosmetic=%d suffix=%d badfilter=%d badfilter_target=%d\n", drop_exact, drop_cos, drop_suf, drop_bf, drop_bft > "/dev/stderr"
  printf "[stats] kept: domain=%d modify=%d subsumed=%d extracted_important=%d routed_invalid=%d\n", dom_out, mod_out, subsumed, extract_out, routed_invalid > "/dev/stderr"
  printf "[stats] residual: domain_or_modify=%d exc_dropped=%d\n", residual, exc_drop > "/dev/stderr"
}
