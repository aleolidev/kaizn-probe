# Prints each member of the JSON object in a file as one line: key, tab, raw JSON value.
# It never decodes a string: it cuts the text at the quotes that are not escaped, and
# copies every value as it came. Exits 1 when the text is not one whole object.
BEGIN { RS = "\"" }

NR > 1 {
  if (inside && escaped) {
    value = value "\""
  } else {
    inside = !inside
    value = value "\""
  }
}

inside {
  value = value $0
  escaped = match($0, /\\+$/) ? RLENGTH % 2 : 0
  next
}

{
  rest = $0
  gsub(/[\t\r\n]/, " ", rest)
  while (match(rest, /[][{}:,]/)) {
    value = value substr(rest, 1, RSTART - 1)
    mark = substr(rest, RSTART, 1)
    rest = substr(rest, RSTART + 1)
    if (depth == 0) {
      if (mark != "{" || begun || value !~ /^ *$/) bad = 1
      begun = 1
      depth = 1
      value = ""
    } else if (mark == "{" || mark == "[") {
      depth++
      value = value mark
    } else if (mark == "}" || mark == "]") {
      depth--
      if (depth == 0) member()
      else value = value mark
    } else if (depth == 1 && mark == ":") {
      gsub(/^ +| +$/, "", value)
      key = substr(value, 2, length(value) - 2)
      value = ""
      keyed = 1
    } else if (depth == 1) {
      member()
    } else {
      value = value mark
    }
  }
  value = value rest
}

function member() {
  gsub(/^ +| +$/, "", value)
  if (keyed && value != "") printf "%s\t%s\n", key, value
  else if (keyed || value != "") bad = 1
  value = ""
  keyed = 0
}

END { exit (bad || !begun || depth != 0 || inside || value !~ /^ *$/) ? 1 : 0 }
