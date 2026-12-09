function find_anchor(s,   i, c, L) {
  L = length(s)
  for (i = 1; i <= L; i++) {
    c = substr(s, i, 1)
    if (c == "^" || c == "$" || c == "/" || c == "|") return i
  }
  return 0
}
BEGIN { bom = sprintf("%c%c%c", 239, 187, 191) }
{
  line = $0
  if (substr(line, 1, 3) == bom) line = substr(line, 4)
  gsub(/\r/, "", line)
  sub(/^[ \t]+/, "", line)
  sub(/[ \t]+$/, "", line)
  if (line == "") { blank++; next }

  # 注释分类：先 trim 再分类
  c1 = substr(line, 1, 1)
  if (c1 == "!") { comment++; next }
  if (c1 == "#") {
    c2 = substr(line, 2, 1)
    if (c2 == "" || index("#@$?^%", c2) == 0) { comment++; next }
  }
  # 头部声明行 [Adblock Plus 2.0]（] 后有内容的扩展化妆规则不受影响）
  if (line ~ /^\[[^][]*\]$/) { header++; next }

  # 网络规则尾随注释：仅 ||/@@|| 规则
  if (line ~ /^(@@)?\|\|/) {
    if (sub(/[ \t]+#.*$/, "", line)) { trailc++; sub(/[ \t]+$/, "", line) }
  }

  # hosts 转换：先剥行内注释，每个域名各出一条
  if (line ~ /^(0\.0\.0\.0|127\.0\.0\.1|::1?|::)([ \t]|$)/) {
    sub(/#.*/, "", line)
    nf = split(line, hf, /[ \t]+/)
    got = 0
    for (hi = 2; hi <= nf; hi++) {
      if (hf[hi] == "") continue
      hd = tolower(hf[hi])
      sub(/\.$/, "", hd)
      if (hd == "") continue
      print "||" hd "^"
      got = 1
    }
    if (!got) hostsjunk++
    next
  }
  # 孤立 IPv6 垃圾行
  if (line ~ /^::/) { hostsjunk++; next }

  # ||http(s):// 前缀剥离：拦截与 @@ 例外同等处理；
  # # 之后视为 URL fragment，只剥 pattern 部分，保留尾部 $ 修饰符
  if (line ~ /^(@@)?\|\|https?:\/\//) {
    hpre = ""
    if (substr(line, 1, 2) == "@@") { hpre = "@@"; line = substr(line, 3) }
    sub(/^\|\|https?:\/\//, "||", line)
    if (index(line, "#")) {
      dpos = index(line, "$")
      if (dpos == 0) {
        sub(/#.*/, "", line)
      } else {
        hpat = substr(line, 1, dpos - 1)
        hopt = substr(line, dpos)
        sub(/#.*/, "", hpat)
        line = hpat hopt
      }
      httpskip++
    }
    if (line != "||" && line !~ /[\^\/$]/) line = line "^"
    line = hpre line
  }

  # ||0.0.0.0. / ||127.0.0.1. 前缀剥离
  if (line ~ /^\|\|0\.0\.0\.0\./) sub(/^\|\|0\.0\.0\.0\./, "||", line)
  if (line ~ /^\|\|127\.0\.0\.1\./) sub(/^\|\|127\.0\.0\.1\./, "||", line)

  # 锚点处理（|| 与 @@||）
  if (line ~ /^(@@)?\|\|/) {
    pre = ""
    start = 1
    if (substr(line, 1, 2) == "@@") { pre = "@@"; start = 3 }
    rest = substr(line, start + 2)
    p = find_anchor(rest)
    if (p) { anchor = substr(rest, 1, p - 1); tail = substr(rest, p) }
    else   { anchor = rest; tail = "" }
    # 锚点段含空白 -> 丢弃
    if (anchor ~ /[ \t]/) { anchorws++; next }
    anchor = tolower(anchor)
    # 裸 ||domain 正向识别补 ^（仅纯主机名字符）
    if (tail == "" && anchor != "" && anchor ~ /^[a-z0-9.-]+$/) tail = "^"
    # 纯域形态去结尾点（不触碰 ||x.$popup 类前缀规则）
    if (tail == "^" && anchor ~ /\.$/) { sub(/\.$/, "", anchor); dotstrip++ }
    # 空修饰符段清理
    if (tail ~ /^\^?\$/) {
      sep = ""
      if (substr(tail, 1, 1) == "^") { sep = "^"; mods = substr(tail, 3) }
      else mods = substr(tail, 2)
      sub(/^,/, "", mods)
      sub(/,$/, "", mods)
      while (gsub(/,,/, ",", mods) > 0) {}
      sub(/^,/, "", mods)
      sub(/,$/, "", mods)
      if (mods == "") tail = sep
      else tail = sep "$" mods
    }
    line = pre "||" anchor tail
  }

  print line
}
END {
  printf "[stats] norm: comment=%d header=%d hosts_junk=%d anchor_ws=%d trail_comment=%d http_skip=%d dot_strip=%d blank=%d\n", comment, header, hostsjunk, anchorws, trailc, httpskip, dotstrip, blank > "/dev/stderr"
}
