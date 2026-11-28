#!/usr/bin/env bash
# Usage: npm run db:reset, then npm run dev, then (in another terminal) bash tests/e2e.sh
# Needs only bash and curl — Git Bash on Windows is enough.
# End-to-end test against `astro dev` on :4321. Each role gets its own cookie jar.
B=http://127.0.0.1:4321; S="Host: dep.localhost:4321"; P="Host: localhost:4321"; O="Origin: http://dep.localhost:4321"
pass=0; fail=0
ok(){ echo "  ✓ $1"; pass=$((pass+1)); }
bad(){ echo "  ✗ $1"; fail=$((fail+1)); }
check(){ if [ "$2" = "$3" ]; then ok "$1"; else bad "$1 (got '$2', want '$3')"; fi; }
has(){ if echo "$2" | grep -q -- "$3"; then ok "$1"; else bad "$1 (missing '$3')"; fi; }
hasnt(){ if echo "$2" | grep -q -- "$3"; then bad "$1 (unexpected '$3')"; else ok "$1"; fi; }

login(){ # $1 = email, $2 = jar
  rm -f "$2"
  curl -s -c "$2" -b "$2" -H "$S" -H "$O" -o /dev/null -X POST --data-urlencode "email=$1" -d "action=request" $B/nevtreh
  local page code
  page=$(curl -s -c "$2" -b "$2" -H "$S" -G --data-urlencode "step=code" --data-urlencode "email=$1" "$B/nevtreh")
  code=$(echo "$page" | grep -o 'num[^>]*>[0-9]\{6\}' | grep -o '[0-9]\{6\}')
  curl -s -c "$2" -b "$2" -H "$S" -H "$O" -o /dev/null -X POST --data-urlencode "email=$1" -d "action=verify&code=$code" $B/nevtreh
}
get(){ curl -s -b "$1" -H "$S" "$B$2"; }
code(){ curl -s -o /dev/null -w "%{http_code}" -b "$1" -H "$S" "$B$2"; }
post(){ # jar path data... → prints redirect location
  local jar=$1 path=$2; shift 2
  curl -s -o /dev/null -w "%{redirect_url}" -b "$jar" -c "$jar" -H "$S" -H "$O" -X POST "$@" "$B$path"
}

J=$(mktemp -d)
for u in president board dotood dotood2 gadaad media media2 legal dev; do login "$u@demo.test" $J/$u.jar; done

echo "── sessions"
check "president dashboard" "$(code $J/president.jar /)" 200
check "maintainer dashboard" "$(code $J/dev.jar /)" 200
has "member sees own name" "$(get $J/dotood2.jar /)" "Билгүүн"

echo "── records: full approval chain (member → head → legal → president)"
loc=$(post $J/dotood2.jar /barimt/shine -d "type=albn-bichig&dept=dotood&visibility=staff&then=submit" \
  --data-urlencode "title=Танхим ашиглах зөвшөөрөл хүсэх тухай" --data-urlencode "f_recipient=Оюутны төвийн удирдлага" --data-urlencode "f_body=10-р сарын 10-нд танхим ашиглах зөвшөөрөл хүсье.")
RID=$(echo "$loc" | grep -o 'barimt/[0-9]*' | grep -o '[0-9]*'); echo "  record #$RID ($loc)"
has "submitted flash" "$loc" "ok=submitted"
pg=$(get $J/dotood2.jar /barimt/$RID)
hasnt "no number while in review (numbers come on approval)" "$pg" "МОХ-ДХ/2627/А/001"
check "…but it can be printed as a draft already" "$(code $J/dotood2.jar /barimt/$RID/hevleh)" 200
has "awaiting the дарга" "$pg" "Хэлтсийн даргын"
has "дарга's queue shows it" "$(get $J/dotood.jar /)" "Танхим ашиглах"
hasnt "other дарга's queue doesn't" "$(get $J/gadaad.jar /)" "Танхим ашиглах"
has "other dept дарга cannot approve" "$(post $J/gadaad.jar /barimt/$RID -d action=approve)" "err=denied"
has "author cannot approve own" "$(post $J/dotood2.jar /barimt/$RID -d action=approve)" "err=denied"
has "reject needs a comment" "$(post $J/dotood.jar /barimt/$RID -d action=reject)" "err=comment"
has "дарга approves" "$(post $J/dotood.jar /barimt/$RID -d action=approve)" "ok=approved"
has "now awaiting Legal" "$(get $J/legal.jar /barimt/$RID)" "Эрх зүйн хэлтсийн"
has "Legal approves" "$(post $J/legal.jar /barimt/$RID -d action=approve)" "ok=approved"
has "the maintainer cannot sign at the President's step" "$(post $J/dev.jar /barimt/$RID -d action=approve)" "err=denied"
has "President approves" "$(post $J/president.jar /barimt/$RID -d action=approve --data-urlencode "comment=Зөвшөөрөв")" "ok=approved"
pg=$(get $J/dotood2.jar /barimt/$RID)
has "status is approved" "$pg" "b-approved"
has "numbered on approval, in the President's format" "$pg" "МОХ-ДХ/2627/А/001"
check "print page renders" "$(code $J/dotood2.jar /barimt/$RID/hevleh)" 200
pr=$(get $J/dotood2.jar /barimt/$RID/hevleh)
has "a letter prints on the official blank" "$pr" 'class="letter'
has "…with the association's address and e-mail" "$pr" "pku_mongolia@163.com"
has "…addressed to the recipient, in brackets" "$pr" "\[Оюутны төвийн удирдлага\]"
has "…its title in brackets" "$pr" "\[Танхим ашиглах зөвшөөрөл хүсэх тухай\]"
has "…the default greeting" "$pr" "Сайн байна уу!"
has "…the reference line with our number" "$pr" "МОХ-ДХ/2627/А/001 дугаартай албан бичиг"
has "…signed by the President who approved it" "$pr" 'l-name">Б. Тэмүүлэн'
M=$(TZ=Asia/Shanghai date +%-m); case $M in 1|4|9|11) SUF=дүгээр;; *) SUF=дугаар;; esac
has "…and dated on the approval day (today's month)" "$pr" "оны $M $SUF сарын"
hasnt "…and no stamp while none is uploaded" "$pr" "/tamga?"
has "approved record is locked" "$(curl -s -o /dev/null -w '%{redirect_url}' -b $J/dotood.jar -H "$S" $B/barimt/$RID/zasah)" "err=denied"

echo "── records: the types added from the President's form"
pg=$(get $J/dotood2.jar /barimt/shine)
has "type list: activity plan" "$pg" "Үйл ажиллагааны төлөвлөгөө"
has "type list: election committee material" "$pg" "Сонгуулийн хорооны материал"
has "type list: constitution amendment" "$pg" "Үндсэн дүрмийн өөрчлөлт"
loc=$(post $J/legal.jar /barimt/shine -d "type=durem&dept=erh-zui&visibility=staff&then=submit" --data-urlencode "title=23.4 дэх заалтыг өөрчлөх" \
  --data-urlencode "f_articles=5-р бүлэг, 23.4" --data-urlencode "f_proposed_text=Шинэ найруулга." --data-urlencode "f_rationale=Үндэслэл.")
DID=$(echo "$loc" | grep -o 'barimt/[0-9]*' | grep -o '[0-9]*')
has "Legal's own amendment goes straight to the President" "$(get $J/legal.jar /barimt/$DID)" "Тэргүүний шийдвэрийг"
loc=$(post $J/dotood2.jar /barimt/shine -d "type=songuuli&dept=dotood&visibility=staff&then=submit" --data-urlencode "title=Сонгуулийн зар" \
  --data-urlencode "f_kind=Сонгуулийн зар" --data-urlencode "f_election=2027–2028 оны удирдлагын сонгууль" --data-urlencode "f_body=Нэр дэвшүүлэх хугацаа эхэллээ.")
EID=$(echo "$loc" | grep -o 'barimt/[0-9]*' | grep -o '[0-9]*')
has "election material waits for Legal" "$(get $J/dotood2.jar /barimt/$EID)" "Эрх зүйн хэлтсийн шийдвэрийг"
has "Legal approves it" "$(post $J/legal.jar /barimt/$EID -d action=approve)" "ok=approved"
has "…and it is done — no President step" "$(get $J/dotood2.jar /barimt/$EID)" "b-approved"
has "a required field is enforced" "$(curl -s -b $J/dotood2.jar -H "$S" -H "$O" -X POST -d "type=tolovlogoo&dept=dotood&visibility=staff&then=save" --data-urlencode "title=x" --data-urlencode "f_period=x" $B/barimt/shine)" "Заавал бөглөнө"

echo "── records: the association's own document kinds"
pg=$(get $J/president.jar '/barimt/shine?type=protokol')
has "a new protocol lists every department head" "$pg" "Сургалтын хэлтэс: О. Энхжин"
has "…and the writer as note-taker" "$pg" 'value="Б. Тэмүүлэн"'
has "a new report lists the department" "$(get $J/dotood2.jar '/barimt/shine?type=tailan')" "Г. Анударь (Хэлтсийн дарга), Э. Билгүүн"
has "a meeting kind must come from the list" "$(curl -s -b $J/president.jar -H "$S" -H "$O" -X POST -d "type=protokol&dept=udirdlaga&visibility=staff&then=save" --data-urlencode "title=x" --data-urlencode "f_meeting_type=Хуурамч" --data-urlencode "f_meeting_date=2026-10-01" --data-urlencode "f_attendees=x" --data-urlencode "f_agenda=x" --data-urlencode "f_decisions=x" $B/barimt/shine)" "Жагсаалтаас сонгоно уу"
loc=$(post $J/legal.jar /barimt/shine -d "type=medegdel&dept=erh-zui&visibility=staff&then=submit" --data-urlencode "title=Намрын улирлын үйл ажиллагаа хаагдаж буй тухай" \
  --data-urlencode "f_body=1. Тухай
1.1. Намрын улирлын үйл ажиллагаа дууслаа." --data-urlencode "f_closing=Энэ хүрээд мэдэгдэж байна.")
MID2=$(echo "$loc" | grep -o 'barimt/[0-9]*' | grep -o '[0-9]*')
has "Legal's notice goes straight to the President" "$(get $J/legal.jar /barimt/$MID2)" "Тэргүүний шийдвэрийг"
has "President approves the notice" "$(post $J/president.jar /barimt/$MID2 -d action=approve)" "ok=approved"
pr=$(get $J/legal.jar /barimt/$MID2/hevleh)
has "notice prints under its own heading" "$pr" '>МЭДЭГДЭЛ<'
has "…numbered with its type letter" "$pr" "МОХ-ЭЗХ/2627/М/001"
has "…with the closing line" "$pr" 'class="closing">Энэ хүрээд'
loc=$(post $J/president.jar /barimt/shine -d "type=choloolol&dept=udirdlaga&visibility=staff&then=submit" --data-urlencode "title=Б. Номин-Эрдэнийг чөлөөлөх тухай" \
  --data-urlencode "f_person=Баяржаргалын Номин-Эрдэнэ" --data-urlencode "f_position=Хэлтсийн дарга" --data-urlencode "f_department=Дотоод хэлтэс" \
  -d "f_term_start=2025-09-28&f_request_date=2025-10-27&f_effective_date=2025-10-27")
CID=$(echo "$loc" | grep -o 'barimt/[0-9]*' | grep -o '[0-9]*')
has "the President's own release is approved on submit" "$(get $J/president.jar /barimt/$CID)" "b-approved"
pr=$(get $J/president.jar /barimt/$CID/hevleh)
has "release prints the association's wording" "$pr" "Гурав. Нөхцөл, журам"
has "…with the dates written out" "$pr" "2025 оны 10 дугаар сарын 27"
has "…and the person signs beside the President" "$pr" 's-name">Баяржаргалын Номин-Эрдэнэ'
has "…numbered ГЦ" "$pr" "МОХ-УД/2627/ГЦ/001"

echo "── records: Хамтын ажиллагаа, in Chinese"
has "the new type is offered" "$(get $J/gadaad.jar /barimt/shine)" "Хамтын ажиллагаа"
loc=$(post $J/gadaad.jar /barimt/shine -d "type=hamtiin&dept=gadaad&visibility=staff&then=submit" --data-urlencode "title=Солонгос оюутны холбоотой хамтран ажиллах санамж бичиг" \
  --data-urlencode "f_lang=中文" --data-urlencode "f_doc_kind=Хамтран ажиллах санамж бичиг" --data-urlencode "f_partner=北京大学韩国留学生会" \
  --data-urlencode "f_body=一、总则
本备忘录由双方友好协商达成。" --data-urlencode "f_annex=活动计划")
HID=$(echo "$loc" | grep -o 'barimt/[0-9]*' | grep -o '[0-9]*')
has "the дарга's own memorandum goes straight to Legal" "$(get $J/gadaad.jar /barimt/$HID)" "Эрх зүйн хэлтсийн"
has "Legal approves it" "$(post $J/legal.jar /barimt/$HID -d action=approve)" "ok=approved"
has "…then the President" "$(post $J/president.jar /barimt/$HID -d action=approve)" "ok=approved"
has "…numbered ХА once approved" "$(get $J/gadaad.jar /barimt/$HID)" "МОХ-ГХ/2627/ХА/001"
pr=$(get $J/gadaad.jar /barimt/$HID/hevleh)
has "it prints under the Chinese heading" "$pr" "《合作谅解备忘录》"
has "…with the Chinese footer" "$pr" "编号: <span class=\"num\">МОХ-ГХ/2627/ХА/001"
has "…and the place in Chinese" "$pr" "中华人民共和国北京市"
has "…signed by 学生会主席 in Latin letters" "$pr" 's-name">B. Temuulen'
has "…by 外交部" "$pr" 's-title">外交部'
has "…and 法务部" "$pr" 's-name">J. Saruul'
has "…dated in Chinese" "$pr" "年.*月.*日"
has "…with the annex after the signatures" "$pr" "附件"
hasnt "…and no Mongolian footer" "$pr" "Бүгд Найрамдах Хятад Ард Улс</p>"

echo "── records: the department wall, open reading"
check "other dept can READ approved record" "$(code $J/gadaad.jar /barimt/$RID)" 200
check "maintainer can read" "$(code $J/dev.jar /barimt/$RID)" 200
check "dept-only draft hidden from other dept" "$(code $J/gadaad.jar /barimt/4)" 404
check "dept-only draft hidden from board (draft)" "$(code $J/board.jar /barimt/4)" 404
check "dept-only draft visible to its author" "$(code $J/legal.jar /barimt/4)" 200
pg=$(curl -s -b $J/dotood2.jar -H "$S" -H "$O" -X POST -d "type=tailan&dept=gadaad&visibility=staff&then=save" --data-urlencode "title=x" --data-urlencode "f_report_kind=Улирлын эцсийн" -d "f_period=2026-09-01&f_period_to=2026-12-20" --data-urlencode "f_work=x" $B/barimt/shine)
has "posting into another dept is refused, with the reason" "$pg" "Энэ хэлтэст бичих эрх танд байхгүй"
check "…and nothing was created" "$(get $J/president.jar '/barimt?dept=gadaad' | grep -c 'class="row-link"[^>]*>x</a>')" 0
check "maintainer can create records (President's powers)" "$(code $J/dev.jar /barimt/shine)" 200
has "records list shows other dept (open read)" "$(get $J/gadaad.jar /barimt)" "Нээлтийн уулзалтын тайлан"
hasnt "records list hides dept-only draft" "$(get $J/gadaad.jar /barimt)" "Гишүүнчлэлийн батламжийн"

echo "── records: paper documents from before the website"
pg=$(get $J/gadaad.jar /barimt/5)
has "a paper document opens for any staff" "$pg" "Цаасан хэлбэрээр батлагдсан — 2026.03.02"
has "…naming who signed it on paper" "$pg" "Г. Тулга"
hasnt "…without an approval chain" "$pg" 'class="stepper"'
has "…its text kept as written" "$pg" "1.1. Энэхүү журмын зорилго"
has "a paper document can't be edited" "$(curl -s -o /dev/null -w '%{redirect_url}' -b $J/president.jar -H "$S" $B/barimt/5/zasah)" "err=denied"
pr=$(get $J/legal.jar /barimt/5/hevleh)
has "prints under the paper's own heading" "$pr" '>ЖУРАМ<'
has "…dated as on the paper" "$pr" "Огноо: 2026 оны 3 дугаар сарын 2"
has "…signed by the paper's signers" "$pr" 's-name">Н. Сувд'
hasnt "…with no stamp" "$pr" 'class="stamp"'
has "…and says where it came from" "$pr" "Цаасан эх хувиас цахим архивт оруулсан"
has "the list marks it and keeps last year" "$(get $J/gadaad.jar '/barimt?year=2025-2026')" "цаасан эх"
has "…the year filter offers last year" "$(get $J/gadaad.jar /barimt)" '<option value="2025-2026"'
hasnt "a paper-only kind is never offered for writing" "$(get $J/president.jar '/barimt/shine?type=zarlal')" "Шинэ зарлал"
check "…nor accepted from a crafted form" "$(post $J/president.jar /barimt/shine -d "type=zarlal&dept=erh-zui&visibility=staff&then=save" --data-urlencode "title=x" --data-urlencode "f_body=x")" ""

echo "── events: President + Media only"
has "dotood дарга cannot create events" "$(curl -s -o /dev/null -w '%{redirect_url}' -b $J/dotood.jar -H "$S" $B/uil-ajillagaa/shine)" "err=denied"
loc=$(post $J/media2.jar /uil-ajillagaa/shine -d "start_date=2026-10-24&start_time=19:00&end_date=2026-10-24&end_time=22:00&dept=gadaad" \
  --data-urlencode "title=Монгол хоолны үдэш" --data-urlencode "summary=Бусад холбооны оюутнуудыг урьж, Монгол хоол танилцуулна." --data-urlencode "location=Оюутны төв")
EID=$(echo "$loc" | grep -o 'ajillagaa/[0-9]*' | grep -o '[0-9]*'); echo "  event #$EID"
has "media member created event" "$loc" "ok=created"
hasnt "draft not on public site" "$(curl -s -H "$P" $B/uil-ajillagaa)" "Монгол хоолны үдэш"
has "organising дарга can add a task" "$(post $J/gadaad.jar /uil-ajillagaa/$EID -d action=add_task -d dept=gadaad -d due=2026-10-20 --data-urlencode "title=Урилга тараах")" "ok=created"
has "a plain member cannot add tasks" "$(post $J/dotood2.jar /uil-ajillagaa/$EID -d action=add_task --data-urlencode "title=x")" "err=denied"
TID=$(get $J/gadaad.jar /uil-ajillagaa/$EID | grep -o 'name="task" value="[0-9]*"' | head -1 | grep -o '[0-9]*')
has "member volunteers (Би хийнэ)" "$(post $J/dotood2.jar /uil-ajillagaa/$EID -d action=take -d task=$TID)" "ok=taken"
pg=$(get $J/gadaad.jar /uil-ajillagaa/$EID)
has "assignee appears in last column with ✋" "$pg" "Э. Билгүүн"
has "…marked as volunteered" "$pg" "Сайн дураар авсан"
AID=$(echo "$pg" | grep -o 'name="assignment" value="[0-9]*"' | head -1 | grep -o '[0-9]*')
has "unrelated дарга can't mark it done" "$(post $J/dotood.jar /uil-ajillagaa/$EID -d action=done -d assignment=$AID)" "err=denied"
has "board can't mark it done" "$(post $J/board.jar /uil-ajillagaa/$EID -d action=done -d assignment=$AID)" "err=denied"
has "assignee marks done" "$(post $J/dotood2.jar /uil-ajillagaa/$EID -d action=done -d assignment=$AID)" "ok=done"
has "media publishes" "$(post $J/media2.jar /uil-ajillagaa/$EID -d action=publish)" "ok=published"
pub=$(curl -s -H "$P" $B/uil-ajillagaa)
has "published event on public site" "$pub" "Монгол хоолны үдэш"
hasnt "seed draft still hidden" "$pub" "Цинхуагийн"
pd=$(curl -s -H "$P" $B/uil-ajillagaa/$EID | tr -d '\n' | sed 's/<[^>]*>//g')
has "public detail shows publisher" "$pd" "Нийтэлсэн: Ц. Мөнхжин"
check "public detail of a draft → 404" "$(curl -s -o /dev/null -w '%{http_code}' -H "$P" $B/uil-ajillagaa/3)" 404

echo "── photos"
echo "/9j/4AAQSkZJRgABAQAAAQABAAD/2wBDAAoHBwgHBgoICAgLCgoLDhgQDg0NDh0VFhEYIx8lJCIfIiEmKzcvJik0KSEiMEExNDk7Pj4+JS5ESUM8SDc9Pjv/2wBDAQoLCw4NDhwQEBw7KCIoOzs7Ozs7Ozs7Ozs7Ozs7Ozs7Ozs7Ozs7Ozs7Ozs7Ozs7Ozs7Ozs7Ozs7Ozs7Ozs7Ozv/wAARCAAwAEADASIAAhEBAxEB/8QAHwAAAQUBAQEBAQEAAAAAAAAAAAECAwQFBgcICQoL/8QAtRAAAgEDAwIEAwUFBAQAAAF9AQIDAAQRBRIhMUEGE1FhByJxFDKBkaEII0KxwRVS0fAkM2JyggkKFhcYGRolJicoKSo0NTY3ODk6Q0RFRkdISUpTVFVWV1hZWmNkZWZnaGlqc3R1dnd4eXqDhIWGh4iJipKTlJWWl5iZmqKjpKWmp6ipqrKztLW2t7i5usLDxMXGx8jJytLT1NXW19jZ2uHi4+Tl5ufo6erx8vP09fb3+Pn6/8QAHwEAAwEBAQEBAQEBAQAAAAAAAAECAwQFBgcICQoL/8QAtREAAgECBAQDBAcFBAQAAQJ3AAECAxEEBSExBhJBUQdhcRMiMoEIFEKRobHBCSMzUvAVYnLRChYkNOEl8RcYGRomJygpKjU2Nzg5OkNERUZHSElKU1RVVldYWVpjZGVmZ2hpanN0dXZ3eHl6goOEhYaHiImKkpOUlZaXmJmaoqOkpaanqKmqsrO0tba3uLm6wsPExcbHyMnK0tPU1dbX2Nna4uPk5ebn6Onq8vP09fb3+Pn6/9oADAMBAAIRAxEAPwDzqiiivMPuQooooAKKKKACiiigAooooAKKKKACiiigAooooAKKKKACiiigAooooAKKKKAP/9k=" | base64 -d > $J/p.jpg   # tiny valid JPEG
loc=$(curl -s -o /dev/null -w "%{redirect_url}" -b $J/media.jar -H "$S" -H "$O" -F action=photo -F "file=@$J/p.jpg;type=image/jpeg" -F "caption=Туршилт" $B/uil-ajillagaa/2)
has "media uploads a photo" "$loc" "ok=photo"
MID=$(get $J/media.jar /uil-ajillagaa/2 | grep -o '/media/[A-Za-z0-9_-]\+' | head -1)
check "photo served publicly" "$(curl -s -o /dev/null -w '%{http_code} %{content_type}' -H "$P" $B$MID)" "200 image/jpeg"
has "photo is edge-cacheable forever" "$(curl -s -D - -o /dev/null -H "$P" $B$MID)" "immutable"
echo "not an image" > $J/fake.jpg
has "a fake .jpg is rejected" "$(curl -s -o /dev/null -w "%{redirect_url}" -b $J/media.jar -H "$S" -H "$O" -F action=photo -F "file=@$J/fake.jpg;type=image/jpeg" $B/uil-ajillagaa/2)" "err=invalid"
has "non-media cannot upload" "$(curl -s -o /dev/null -w "%{redirect_url}" -b $J/dotood.jar -H "$S" -H "$O" -F action=photo -F "file=@$J/p.jpg;type=image/jpeg" $B/uil-ajillagaa/2)" "err=denied"
has "past event shows cover publicly" "$(curl -s -H "$P" $B/uil-ajillagaa)" "/media/"

echo "── official stamp"
check "settings: President only" "$(code $J/president.jar /tohirgoo)" 200
check "…not the board" "$(code $J/board.jar /tohirgoo)" 404
check "…not the maintainer (official signing is the President's alone)" "$(code $J/dev.jar /tohirgoo)" 404
check "…and a дарга cannot post to it" "$(curl -s -o /dev/null -w '%{http_code}' -b $J/legal.jar -H "$S" -H "$O" -X POST -F action=stamp -F "file=@$J/p.jpg;type=image/jpeg" $B/tohirgoo)" 404
echo "iVBORw0KGgoAAAANSUhEUgAAAEAAAABACAYAAACqaXHeAAABs0lEQVR42u1bwRECMQg8qMEirMgircgi7EFfzjiOehAWQnR55wK7B4SEZNsolL8WqVR2PhxvlnGn60V+ggAr4JmESFfQVWTIKsCziJCOsV2ZKyQTOOovZeqRDKOyklaGTkEaUrV8IfXrauC/6RpJxBIFXwk8wyZdGfwnGzyeINXgszL6qI1SAX60SELo2ZvDTYDHqBGDooR77U0z5vlbhFtHqshv3woaPAJ4dE6P7YqMxwzwr3NZ8kl4GRxJWlngR0mwYlLU36+oDTLsUGSMVhRGDx2o8weNLiOV4L0kvNr0brxufy66iutnhQI9AFX2dpW9PKAruj8yDBgCJIAEkAASQAJIwPxd2axaRL27p9Vkr7plCHQ6nJhRitMDvLunDl5g/fuW3S3EAypJQO9C1aMUPTaa0RFj1XKI4D14yCAh2ncId4a8HRkkCYjW2CdhczRaSaEJbNUeRxgUCYcWFyRQJHjrCsS8kCsyGSRULI/w5mj0NlZH8C4P2ANd7Q0oO9ylMPKW5mzwQx5gAfzzl6WzM3qlHj6YmLFTQ27B2xBQRUTbR1OZZCz1bK5LbFMoFJPcAV19sGmRciE2AAAAAElFTkSuQmCC" | base64 -d > $J/stamp.png
has "a fake image is refused" "$(curl -s -o /dev/null -w "%{redirect_url}" -b $J/president.jar -H "$S" -H "$O" -F action=stamp -F "file=@$J/fake.jpg;type=image/jpeg" $B/tohirgoo)" "err=image"
has "President uploads the stamp" "$(curl -s -o /dev/null -w "%{redirect_url}" -b $J/president.jar -H "$S" -H "$O" -F action=stamp -F "file=@$J/stamp.png;type=image/png" $B/tohirgoo)" "ok=stamp"
check "stamp is served to logged-in staff" "$(curl -s -o /dev/null -w '%{http_code} %{content_type}' -b $J/dotood2.jar -H "$S" $B/tamga)" "200 image/png"
has "…and never stored in any cache" "$(curl -s -D - -o /dev/null -b $J/dotood2.jar -H "$S" $B/tamga)" "no-store"
has "…not without a login" "$(curl -s -o /dev/null -w '%{redirect_url}' -H "$S" $B/tamga)" "/nevtreh"
check "…not on the public host" "$(curl -s -o /dev/null -w '%{http_code}' -H "$P" $B/tamga)" 404
SID=$(get $J/president.jar /tohirgoo | grep -o 'tamga?v=[A-Za-z0-9_-]*' | head -1 | cut -d= -f2)
check "…and not through the public photo route" "$(curl -s -o /dev/null -w '%{http_code}' -H "$P" $B/media/$SID)" 404
hasnt "the round stamp never goes on the official blank" "$(get $J/dotood2.jar /barimt/$RID/hevleh)" "/tamga?"
has "…it goes on the President-approved notice" "$(get $J/legal.jar /barimt/$MID2/hevleh)" '/tamga?v='
has "President uploads the square stamp" "$(curl -s -o /dev/null -w "%{redirect_url}" -b $J/president.jar -H "$S" -H "$O" -F action=stamp -F kind=square -F "file=@$J/stamp.png;type=image/png" $B/tohirgoo)" "ok=stamp"
check "…served to staff at its own address" "$(curl -s -o /dev/null -w '%{http_code} %{content_type}' -b $J/dotood2.jar -H "$S" "$B/tamga?kind=square")" "200 image/png"
has "…and the letter now carries it" "$(get $J/dotood2.jar /barimt/$RID/hevleh)" "tamga?kind=square"
hasnt "…while the notice keeps the round one" "$(get $J/legal.jar /barimt/$MID2/hevleh)" "kind=square"
has "a Chinese memorandum carries the square stamp too" "$(get $J/gadaad.jar /barimt/$HID/hevleh)" "tamga?kind=square"
pr=$(get $J/president.jar /barimt/3/hevleh)
hasnt "a report approved by a дарга gets no stamp" "$pr" "/tamga?v="
has "…and is signed by the department's members" "$pr" 's-title">Хэлтсийн гишүүд'
has "…each of them by name" "$pr" 's-name">Ц. Мөнхжин'
hasnt "the unapproved amendment gets no stamp" "$(get $J/legal.jar /barimt/$DID/hevleh)" "/tamga?v="
has "audit log shows the stamp change" "$(get $J/president.jar /burtgel)" "Тамга сольсон"
has "President removes the stamp" "$(post $J/president.jar /tohirgoo -d action=remove_stamp)" "ok=removed"
hasnt "…and it is gone from the print" "$(get $J/legal.jar /barimt/$MID2/hevleh)" "/tamga?v="
has "…the square one stays until removed on its own" "$(get $J/dotood2.jar /barimt/$RID/hevleh)" "tamga?kind=square"
has "President removes the square stamp" "$(post $J/president.jar /tohirgoo -d action=remove_stamp -d kind=square)" "ok=removed"
check "…and it is gone too" "$(code $J/dotood2.jar '/tamga?kind=square')" 404
check "…and from /tamga" "$(code $J/dotood2.jar /tamga)" 404

echo "── participation report"
pg=$(get $J/president.jar /oroltsoo)
has "President sees everyone" "$pg" "Г. Анударь"
has "…including people with zero jobs" "$pg" "Д. Номин"
pg=$(get $J/dotood2.jar /oroltsoo)
has "member sees own history" "$pg" "Миний оролцоо"
hasnt "member doesn't see others" "$pg" "Д. Номин"
hasnt "member can't peek via ?user=" "$(get $J/dotood2.jar '/oroltsoo?user=2')" "Д. Номин"

echo "── members, invites, renewal"
# creating an invite redirects (a reload can't make a second one); the link shows once on the next page
check "creating an invite redirects, so a reload can't repeat it" "$(curl -s -o /dev/null -w '%{http_code}' -b $J/president.jar -H "$S" -H "$O" -d "action=invite&role=member&dept=surgalt" --data-urlencode "name=Н. Давхар" $B/gishuud)" 302
pg=$(curl -s -L -b $J/president.jar -c $J/president.jar -H "$S" -H "$O" -d "action=invite&student_id=2501110099&role=member&dept=surgalt" --data-urlencode "name=Н. Туршилт" $B/gishuud)
LINK=$(echo "$pg" | grep -o 'value="http://dep.localhost:4321/urilga/[^"]*"' | cut -d'"' -f2); TOK=${LINK##*/}
has "President gets a one-time invite link" "$LINK" "/urilga/"
has "a plain дарга cannot invite" "$(post $J/dotood.jar /gishuud -d action=invite -d student_id=1234567 -d role=member -d dept=dotood -d name=x)" "err=denied"
has "deputy (Legal) can invite a member" "$(curl -s -L -b $J/legal.jar -c $J/legal.jar -H "$S" -H "$O" -d "action=invite&student_id=2501110098&role=member&dept=dotood&name=Deputy+Test" $B/gishuud)" "Урилга үүслээ"
has "deputy cannot invite board" "$(curl -s -b $J/legal.jar -H "$S" -H "$O" -X POST -d "action=invite&student_id=2501110097&role=board&dept=udirdlaga&name=x" $B/gishuud)" "Энэ эрхийг олгох боломжгүй"
check "invite page opens without login" "$(curl -s -o /dev/null -w '%{http_code}' -H "$S" $B/urilga/$TOK)" 200
has "a school address is accepted" "$(curl -s -o /dev/null -w '%{redirect_url}' -H "$S" -H "$O" -X POST -d "action=email&email=2600000001@stu.pku.edu.cn" $B/urilga/$TOK)" "step=code"
rm -f $J/new.jar
curl -s -c $J/new.jar -b $J/new.jar -H "$S" -H "$O" -o /dev/null -X POST -d "action=email&email=new.person@demo.test" $B/urilga/$TOK
C=$(curl -s -c $J/new.jar -b $J/new.jar -H "$S" "$B/urilga/$TOK?step=code" | grep -o 'num[^>]*>[0-9]\{6\}' | grep -o '[0-9]\{6\}')
has "invitee verifies and is logged in" "$(curl -s -o /dev/null -w "%{redirect_url}" -c $J/new.jar -b $J/new.jar -H "$S" -H "$O" -X POST -d "action=verify&code=$C" $B/urilga/$TOK)" "ok=created"
has "new member lands on their dashboard" "$(get $J/new.jar /)" "Туршилт"
has "link is dead after use" "$(curl -s -H "$S" $B/urilga/$TOK)" "Урилга хүчингүй"
has "President sees who claimed with which email" "$(get $J/president.jar /gishuud)" "new.person@demo.test"
check "renewal page for President" "$(code $J/president.jar /gishuud/shine-jil)" 200
has "renewal page refused to a дарга" "$(curl -s -o /dev/null -w '%{redirect_url}' -b $J/dotood.jar -H "$S" $B/gishuud/shine-jil)" "err=denied"
NEWID=$(get $J/president.jar /gishuud | grep -o 'href="/gishuud/[0-9]*"' | grep -o '[0-9]*' | sort -n | tail -1)
has "President removes the new member" "$(post $J/president.jar /gishuud -d action=remove -d user=$NEWID)" "ok=removed"
has "removed member is logged out instantly" "$(curl -s -o /dev/null -w '%{redirect_url}' -b $J/new.jar -H "$S" $B/)" "/nevtreh"
has "President cannot remove themselves" "$(post $J/president.jar /gishuud -d action=remove -d user=1)" "err=denied"
# Someone who left can come back: a new invite, the same address → their old account, history intact
pg=$(curl -s -L -b $J/president.jar -c $J/president.jar -H "$S" -H "$O" -d "action=invite&student_id=&role=member&dept=gadaad" --data-urlencode "name=Н. Туршилт" $B/gishuud)
LINK=$(echo "$pg" | grep -o 'value="http://dep.localhost:4321/urilga/[^"]*"' | cut -d'"' -f2); TOK=${LINK##*/}
has "a former member's address is accepted on a new invite" "$(curl -s -o /dev/null -w '%{redirect_url}' -c $J/new.jar -b $J/new.jar -H "$S" -H "$O" -X POST -d "action=email&email=new.person@demo.test" $B/urilga/$TOK)" "step=code"
C=$(curl -s -c $J/new.jar -b $J/new.jar -H "$S" "$B/urilga/$TOK?step=code" | grep -o 'num[^>]*>[0-9]\{6\}' | grep -o '[0-9]\{6\}')
has "…they verify and are back in" "$(curl -s -o /dev/null -w "%{redirect_url}" -c $J/new.jar -b $J/new.jar -H "$S" -H "$O" -X POST -d "action=verify&code=$C" $B/urilga/$TOK)" "ok=created"
check "…on their old account" "$(get $J/president.jar /gishuud | grep -o 'href="/gishuud/[0-9]*"' | grep -o '[0-9]*' | sort -n | tail -1)" "$NEWID"
has "…in the new department" "$(get $J/president.jar /gishuud/$NEWID)" "Гадаад харилцааны\|Гадаад"

echo "── member pages"
pg=$(get $J/president.jar '/gishuud/bichig?id=all&date=2026-09-26')
has "duty letters: one for each head" "$pg" "ХЭЛТСИЙН ДАРГЫН ҮҮРЭГ"
has "…each member" "$pg" "ХЭЛТСИЙН ГИШҮҮНИЙ ҮҮРЭГ"
has "…and the President" "$pg" "ХОЛБООНЫ ТЭРГҮҮНИЙ ҮҮРЭГ"
has "…dated for the Их Хуралдаан" "$pg" "2026 оны 9 дүгээр сарын 26"
hasnt "…but not for the board" "$pg" "Д. Номин"
has "a member prints their own letter" "$(get $J/dotood2.jar /gishuud/bichig)" "Э. Билгүүн"
check "…but not everyone's" "$(code $J/dotood2.jar '/gishuud/bichig?id=all')" 404
check "…nor someone else's" "$(code $J/dotood2.jar '/gishuud/bichig?id=3')" 404
has "an invite without a student ID is fine" "$(curl -s -L -b $J/president.jar -c $J/president.jar -H "$S" -H "$O" -d "action=invite&student_id=&role=member&dept=media" --data-urlencode "name=Б. Эсэншихэр" $B/gishuud)" "Урилга үүслээ"
has "…but a malformed one is refused" "$(curl -s -b $J/president.jar -H "$S" -H "$O" -X POST -d "action=invite&student_id=12ab&role=member&dept=media" --data-urlencode "name=x" $B/gishuud)" "зөвхөн тооноос"
has "a member can't be invited into the leadership" "$(curl -s -b $J/president.jar -H "$S" -H "$O" -X POST -d "action=invite&student_id=&role=member&dept=udirdlaga" --data-urlencode "name=x" $B/gishuud)" "таван хэлтсийн аль нэгэнд"
has "…nor moved there" "$(post $J/president.jar /gishuud -d action=change -d user=8 -d role=member -d dept=udirdlaga -d back=/gishuud/8)" "err=wrong_dept"
has "a board member always lands in the leadership" "$(post $J/president.jar /gishuud -d action=change -d user=2 -d role=board -d dept=media -d back=/gishuud/2)" "ok=saved"
has "…whatever department was sent" "$(get $J/president.jar /gishuud/2)" "<span>Удирдлага</span>"
check "a member opens their own page" "$(code $J/dotood2.jar /gishuud/4)" 200
check "…but not someone else's" "$(code $J/dotood2.jar /gishuud/3)" 404
has "President changes an e-mail" "$(post $J/president.jar /gishuud -d action=email -d user=6 -d back=/gishuud/6 --data-urlencode email=surgalt.new@demo.test)" "ok=saved"
has "…and it shows in the list" "$(get $J/president.jar /gishuud)" "surgalt.new@demo.test"
has "an e-mail already in use is refused" "$(post $J/president.jar /gishuud -d action=email -d user=6 -d back=/gishuud/6 --data-urlencode email=board@demo.test)" "err=email_taken"
has "a дарга cannot change e-mails" "$(post $J/dotood.jar /gishuud -d action=email -d user=4 --data-urlencode email=x@demo.test)" "err=denied"
has "'my documents' shows my own" "$(get $J/dotood2.jar '/barimt?view=mine')" "Танхим ашиглах"
hasnt "…and not other people's" "$(get $J/dotood2.jar '/barimt?view=mine')" "Нээлтийн уулзалтын тайлан"
has "nav shows the waiting count to the President" "$(get $J/president.jar /)" 'class="count hot"'

echo "── audit & hosts"
check "audit log: President" "$(code $J/president.jar /burtgel)" 200
check "audit log: maintainer" "$(code $J/dev.jar /burtgel)" 200
check "audit log hidden from members" "$(code $J/dotood2.jar /burtgel)" 404
has "audit recorded the approval" "$(get $J/president.jar /burtgel)" "Баталсан"
check "public host: /dep is 404" "$(curl -s -o /dev/null -w '%{http_code}' -H "$P" $B/dep/barimt)" 404
check "public home renders" "$(curl -s -o /dev/null -w '%{http_code}' -H "$P" $B/)" 200
has "staff pages are noindex + private, no-cache" "$(curl -s -D - -o /dev/null -b $J/president.jar -H "$S" $B/)" "private, no-cache"
check "logout" "$(curl -s -o /dev/null -w '%{http_code}' -b $J/board.jar -H "$S" -H "$O" -X POST $B/gar)" 302

echo "── public site"
pub(){ curl -s -H "$P" "$B$1"; }
for pg in / /taniltsuulga /udirdlaga /uil-ajillagaa /shine-oyutan /holboo-barih; do
  check "public $pg renders" "$(curl -s -o /dev/null -w '%{http_code}' -H "$P" $B$pg)" 200
done
has "nav lists all five pages" "$(pub /)" "Удирдлагын баг"
has "about page shows the goals" "$(pub /taniltsuulga)" "Үндсэн дүрэм"
has "team page lists the President" "$(pub /udirdlaga)" "Тэмүүлэн"
has "team page lists members" "$(pub /udirdlaga)" "Билгүүн"
hasnt "maintainer is not on the team page" "$(pub /udirdlaga)" "Техникийн"
has "contact page has the email" "$(pub /holboo-barih)" "pku_mongolia@163.com"
hasnt "no Mongolian script in the title band" "$(pub /)" "band-script"
has "footer shows the Chinese name" "$(pub /)" "北京大学蒙古国留学生学生会"
has "about page: the President's wording" "$(pub /taniltsuulga)" "Жилээс жилд өсөж дэвшинэ"
has "about page: the yearly calendar from the constitution" "$(pub /taniltsuulga)" "Намрын улирал, 2-р долоо хоног"
has "newcomer guide: the two deadlines" "$(pub /shine-oyutan)" "24 цагт"
has "newcomer guide: in the menu" "$(pub /)" 'href="/shine-oyutan"'
has "contact page: the Gmail address" "$(pub /holboo-barih)" "pkumongolia@gmail.com"
has "about page links the full constitution" "$(pub /taniltsuulga)" 'href="/files/undsen-durem-2025-11-08.pdf"'
has "…and so does every page's footer" "$(pub /)" "Үндсэн дүрэм (PDF)"
check "the constitution PDF is served to everyone" "$(curl -s -o /dev/null -w '%{http_code} %{content_type}' -H "$P" $B/files/undsen-durem-2025-11-08.pdf)" "200 application/pdf"
has "member hides themselves" "$(post $J/dotood2.jar /gishuud -d action=public_off -d user=4)" "ok=saved"
hasnt "…and is gone from the team page" "$(pub /udirdlaga)" "Билгүүн"
has "other dept head cannot toggle them" "$(post $J/gadaad.jar /gishuud -d action=public_on -d user=4)" "err=denied"
has "member shows themselves again" "$(post $J/dotood2.jar /gishuud -d action=public_on -d user=4)" "ok=saved"
has "…and is back" "$(pub /udirdlaga)" "Билгүүн"

echo "── team photos"
# A 1×1 PNG, and a text file pretending to be one.
printf '%s' 'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==' | base64 -d > $J/p.png
printf 'not an image' > $J/fake.png
hasnt "no photos yet: initials only" "$(pub /udirdlaga)" 'src="/media/'
has "member uploads their own photo" "$(post $J/dotood2.jar /gishuud -F action=photo -F user=4 -F back=/gishuud/4 -F "file=@$J/p.png;type=image/png")" "ok=portrait"
TP=$(pub /udirdlaga)
has "…it's on the team page" "$TP" 'src="/media/'
PHOTO=$(echo "$TP" | grep -o '/media/[A-Za-z0-9_-]\+' | head -1)
check "…and served to everyone" "$(curl -s -o /dev/null -w '%{http_code} %{content_type}' -H "$P" $B$PHOTO)" "200 image/png"
has "team page: President first, in the leadership section" "$TP" 'member lead'
has "team page: every department has its own block" "$TP" 'id="d-erh-zui"'
has "a fake image is refused" "$(post $J/dotood2.jar /gishuud -F action=photo -F user=4 -F back=/gishuud/4 -F "file=@$J/fake.png;type=image/png")" "err=image"
has "other dept head cannot set someone's photo" "$(post $J/gadaad.jar /gishuud -F action=photo -F user=4 -F "file=@$J/p.png;type=image/png")" "err=denied"
check "maintainer can open a member's page (to load photos)" "$(code $J/dev.jar /gishuud/5)" 200
has "…and set their photo" "$(post $J/dev.jar /gishuud -F action=photo -F user=5 -F back=/gishuud/5 -F "file=@$J/p.png;type=image/png")" "ok=portrait"
has "…and sees the role form there (President's powers)" "$(get $J/dev.jar /gishuud/5)" 'id="role-h"'
has "photo change is in the audit log" "$(get $J/president.jar /burtgel)" "Зураг сольсон"
has "member removes their photo" "$(post $J/dotood2.jar /gishuud -d action=photo_remove -d user=4 -d back=/gishuud/4)" "ok=portrait_removed"
check "…its bytes are gone" "$(curl -s -o /dev/null -w '%{http_code}' -H "$P" $B$PHOTO)" 404

echo "── jobs (Ажлууд)"
has "a member can't add jobs" "$(post $J/dotood2.jar /ajil/shine -d dept=dotood -d visibility=dept --data-urlencode "title=x")" "err=denied"
has "…nor can the board" "$(post $J/board.jar /ajil/shine -d dept=media -d visibility=dept --data-urlencode "title=x")" "err=denied"
loc=$(post $J/dotood.jar /ajil/shine -d dept=dotood -d owner=4 -d visibility=dept -d due=2026-10-20 --data-urlencode "title=Танхимын түрээсийн гэрээ" --data-urlencode "notes=Оюутны төвтэй ярих")
JID=$(echo "$loc" | grep -o 'ajil/[0-9]*' | grep -o '[0-9]*'); echo "  job #$JID ($loc)"
has "the дарга adds a job and appoints a member" "$loc" "ok=created"
has "…the appointment is in its history" "$(get $J/dotood2.jar /ajil/$JID)" "хариуцагч томилсон"
has "…it's on the board" "$(get $J/dotood2.jar /ajil)" "Танхимын түрээсийн гэрээ"
has "…the department sees it" "$(get $J/dotood.jar /ajil)" "Танхимын түрээсийн гэрээ"
has "…the board sees it" "$(get $J/board.jar /ajil)" "Танхимын түрээсийн гэрээ"
hasnt "…another department doesn't" "$(get $J/gadaad.jar /ajil)" "Танхимын түрээсийн гэрээ"
check "…not even by its address" "$(code $J/gadaad.jar /ajil/$JID)" 404
has "…and it's on the хариуцагч's dashboard" "$(get $J/dotood2.jar /)" "Танхимын түрээсийн гэрээ"
has "a дарга can't add jobs to another department" "$(curl -s -b $J/dotood.jar -H "$S" -H "$O" -X POST -d "dept=media&visibility=dept" --data-urlencode "title=x" $B/ajil/shine)" "Хэлтэс сонгоно уу"
has "the хариуцагч starts it, with a note" "$(post $J/dotood2.jar /ajil/$JID -d action=status -d status=doing --data-urlencode "note=Гэрээний төслийг авсан")" "ok=saved"
pg=$(get $J/dotood.jar /ajil/$JID)
has "…the дарга sees it in progress" "$pg" 'b-job-doing'
has "…with the note" "$pg" "Гэрээний төслийг авсан"
has "a note on its own" "$(post $J/dotood2.jar /ajil/$JID -d action=status -d action=note --data-urlencode "note=Даваа гарагт гарын үсэг зурна")" "ok=saved"
has "…needs text" "$(post $J/dotood2.jar /ajil/$JID -d action=status -d action=note -d note=)" "err=invalid"
has "the хариуцагч of a job their дарга set up can't cancel it" "$(post $J/dotood2.jar /ajil/1 -d action=status -d status=cancelled)" "err=denied"
has "the maintainer can't take a job (not on the team)" "$(post $J/dev.jar /ajil/$JID -d action=take)" "err=denied\|^$"
has "the дарга opens it to everyone" "$(post $J/dotood.jar /ajil/$JID -d action=save -d dept=dotood -d owner=4 -d visibility=staff -d due=2026-10-20 --data-urlencode "title=Танхимын түрээсийн гэрээ" -d notes=)" "ok=saved"
has "…now another department sees it" "$(get $J/gadaad.jar /ajil)" "Танхимын түрээсийн гэрээ"
check "…and can open it" "$(code $J/gadaad.jar /ajil/$JID)" 200
has "…but can't move it" "$(post $J/gadaad.jar /ajil/$JID -d action=status -d status=done)" "err=denied"
has "the хариуцагч finishes it" "$(post $J/dotood2.jar /ajil/$JID -d action=status -d status=done)" "ok=done"
has "…it's in the done column" "$(get $J/dotood2.jar /ajil)" "b-job-done\|col-done"
hasnt "…and off the dashboard" "$(get $J/dotood2.jar /)" "Танхимын түрээсийн гэрээ"
has "the department page lists open jobs" "$(get $J/dotood.jar /heltes/dotood)" "Гишүүдийн жагсаалтыг шинэчлэх"
has "the audit log records it" "$(get $J/president.jar '/burtgel?cat=job')" "Ажлыг дуусгасан"
has "a job nobody is on is offered on the dashboard" "$(get $J/media2.jar /)" "Шинэ гишүүдэд танилцуулга бэлтгэх"
has "…a member from another department takes it" "$(post $J/media2.jar /ajil/5 -d action=take)" "ok=taken"
has "…then nobody else can" "$(post $J/gadaad.jar /ajil/5 -d action=take)" "err=denied"
has "…it's in the history" "$(get $J/board.jar /ajil/5)" "ажлыг өөрөө авсан"
has "…the хариуцагч can step down" "$(post $J/media2.jar /ajil/5 -d action=release)" "ok=dropped"
has "…and it needs someone again" "$(get $J/gadaad.jar /ajil)" "Хүн хэрэгтэй"
has "only the хариуцагч steps down" "$(post $J/dotood.jar /ajil/1 -d action=release)" "err=denied"
pg=$(get $J/dotood2.jar /oroltsoo)
has "participation counts jobs outside events: the finished one" "$pg" "Танхимын түрээсийн гэрээ"
has "…linked to the job" "$pg" "/ajil/$JID"
pg=$(get $J/media2.jar /oroltsoo)
has "…a job you took and stepped down from shows as dropped" "$pg" "Шинэ гишүүдэд танилцуулга бэлтгэх"
has "…marked Орхисон" "$pg" "Орхисон"
has "…and the President sees the jobs column" "$(get $J/president.jar /oroltsoo)" ">Ажлууд<"

echo "── jobs: joining to help (Нэгдэх)"
J2=$(echo "$(post $J/dotood.jar /ajil/shine -d dept=dotood -d owner=4 -d visibility=staff --data-urlencode "title=Төсвийн төлөвлөгөө гаргах")" | grep -o 'ajil/[0-9]*' | grep -o '[0-9]*'); echo "  job #$J2"
has "someone else's job offers «Нэгдэх» on the board" "$(get $J/media2.jar /ajil)" 'value="join"'
has "…and on its page" "$(get $J/media2.jar /ajil/$J2)" "Туслах уу?"
has "a member of another department joins without being appointed" "$(post $J/media2.jar /ajil/$J2 -d action=join)" "ok=joined"
has "…joining twice does nothing" "$(post $J/media2.jar /ajil/$J2 -d action=join)" "err=denied"
pg=$(get $J/dotood.jar /ajil/$J2)
has "…the job lists who is helping" "$pg" "Хамт хийж буй"
has "…by name" "$pg" "Ц. Мөнхжин"
has "…and the history says they joined" "$pg" "туслахаар нэгдсэн"
has "…the хариуцагч stays the same" "$pg" "Э. Билгүүн"
has "the helper sees it on their dashboard" "$(get $J/media2.jar /)" "туслаж байна"
has "…writes a progress note" "$(post $J/media2.jar /ajil/$J2 -d action=status -d action=note --data-urlencode "note=Өнгөрсөн жилийн төсвийг цуглуулсан")" "ok=saved"
has "…but the stages stay with the хариуцагч" "$(post $J/media2.jar /ajil/$J2 -d action=status -d status=done)" "err=denied"
has "the хариуцагч can't join their own job" "$(post $J/dotood2.jar /ajil/$J2 -d action=join)" "err=denied"
has "the maintainer can't join (not on the team)" "$(post $J/dev.jar /ajil/$J2 -d action=join)" "err=denied"
has "another person joins too" "$(post $J/gadaad.jar /ajil/$J2 -d action=join)" "ok=joined"
has "…and steps back" "$(post $J/gadaad.jar /ajil/$J2 -d action=leave)" "ok=left"
has "…which the history keeps" "$(get $J/dotood.jar /ajil/$J2)" "туслахаа больсон"
has "only a helper can step back" "$(post $J/gadaad.jar /ajil/$J2 -d action=leave)" "err=denied"
has "the хариуцагч finishes it" "$(post $J/dotood2.jar /ajil/$J2 -d action=status -d status=done)" "ok=done"
pg=$(get $J/media2.jar /oroltsoo)
has "participation credits the helper" "$pg" "Төсвийн төлөвлөгөө гаргах"
has "…as a volunteer helper" "$pg" "туслагчаар"
hasnt "…but not someone who joined and stepped back" "$(get $J/president.jar "/oroltsoo?user=5")" "Төсвийн төлөвлөгөө гаргах"
J3=$(echo "$(post $J/president.jar /ajil/shine -d dept=gadaad -d owner=$NEWID -d visibility=staff --data-urlencode "title=Урилгын жагсаалт")" | grep -o 'ajil/[0-9]*' | grep -o '[0-9]*')
has "removing someone…" "$(post $J/president.jar /gishuud -d action=remove -d user=$NEWID)" "ok=removed"
pg=$(get $J/gadaad.jar /ajil/$J3)
has "…lets go of their open jobs" "$pg" "Хэн ч аваагүй"
has "…so others can take them" "$pg" 'value="take"'

echo "── budget (Төсөв)"
pb=$(curl -s -H "$P" $B/tosov)
has "public budget page" "$pb" "Зарлага бүрээр"
has "…shows the money collected" "$pb" "¥4,410"
has "…under its new name" "$pb" "Цугласан хөрөнгө"
has "…what was spent, summed from the lines" "$pb" "¥775.10"
has "…and what is left (collected − spent)" "$pb" "¥3,634.90"
has "…the planned budget from the sheet" "$pb" "¥5,860"
hasnt "…the planned table has no explanation paragraph" "$pb" "Эдгээрт мөнгө хараахан гараагүй"
has "…and who keeps it" "$pb" "Төсвийн хариуцагч: О. Энхжин"
has "planned lines show their state: can buy" "$pb" "ps-can"
has "…postponed" "$pb" "Хойшлуулсан"
has "…can't buy" "$pb" "Авах боломжгүй"
has "…хуушуур, 450 × ¥5" "$pb" "¥2,250.00"
has "…the planned total" "$pb" "¥4,910.00"
has "…buying it all would run short" "$pb" "¥1,275.10</b> дутна"
has "the menu links to it" "$(curl -s -H "$P" $B/)" 'href="/tosov"'
has "the home page shows it at a glance" "$(curl -s -H "$P" $B/)" "Холбооны төсөв"
has "it is in the sitemap" "$(curl -s -H "$P" $B/sitemap.xml)" "/tosov</loc>"
check "staff budget page" "$(code $J/dotood2.jar /tosov)" 200
hasnt "a member who doesn't keep it gets no form" "$(get $J/dotood2.jar /tosov)" 'value="add"'
has "…and is told who does" "$(get $J/dotood2.jar /tosov)" "О. Энхжин</b> хөтөлдөг"
has "nobody else may add a line — not a member" "$(post $J/dotood2.jar /tosov -d action=add -d date=2026-10-01 -d item=x -d qty=1 -d unit=1)" "err=denied"
has "…not the President" "$(post $J/president.jar /tosov -d action=add -d date=2026-10-01 -d item=x -d qty=1 -d unit=1)" "err=denied"
has "…not the maintainer" "$(post $J/dev.jar /tosov -d action=add -d date=2026-10-01 -d item=x -d qty=1 -d unit=1)" "err=denied"
has "…nor change the numbers" "$(post $J/board.jar /tosov -d action=year -d planned=1 -d funds=1)" "err=denied"
has "the President can't make himself the keeper" "$(post $J/president.jar /gishuud -d action=budget_on -d user=1 -d back=/gishuud/1)" "err=denied"
has "the deputy can't name a keeper" "$(post $J/legal.jar /gishuud -d action=budget_on -d user=4 -d back=/gishuud/4)" "err=denied"
has "the President's member page offers it" "$(get $J/president.jar /gishuud/4)" "Төсвийн хариуцагчаар томилох"
has "the President names a keeper" "$(post $J/president.jar /gishuud -d action=budget_on -d user=4 -d back=/gishuud/4)" "ok=budget_keeper"
has "…shown on the member list" "$(get $J/president.jar /gishuud)" "төсөв</span>"
has "the keeper now gets the form" "$(get $J/dotood2.jar /tosov)" 'value="add"'
TODAY=$(TZ=Asia/Shanghai date +%Y-%m-%d)
LATER=$(TZ=Asia/Shanghai date -d '+10 day' +%Y-%m-%d)
loc=$(post $J/dotood2.jar /tosov -d action=add -d date=$TODAY --data-urlencode "item=Цаас, A4 багц" --data-urlencode "purpose=Бичиг хэрэг" -d qty=3 --data-urlencode "unit=25.50" -d total=1)
has "the keeper adds a line" "$loc" "ok=budget_added"
pb=$(curl -s -H "$P" $B/tosov)
has "…it is public at once" "$pb" "Цаас, A4 багц"
has "…with the total computed (3 × 25.50), not typed" "$pb" "¥76.50"
has "…and the spent sum moves" "$pb" "¥851.60"
pg=$(curl -s -b $J/dotood2.jar -H "$S" -H "$O" -X POST -d action=add -d date=2999-01-01 -d item= -d qty=0 -d unit=abc $B/tosov)
has "a bad line is refused with every problem listed" "$pg" "Дараах зүйлсийг засна уу"
has "…a future date" "$pg" "Ирээдүйн огноо"
has "…a zero quantity" "$pg" "нэг бүхэл тоогоор"
has "a quantity is one whole number — no ranges, no fractions" "$(curl -s -b $J/dotood2.jar -H "$S" -H "$O" -X POST -d action=add -d kind=planned -d date=$TODAY -d item=x -d qty=300-450 -d unit=1 $B/tosov)" "нэг бүхэл тоогоор"
has "the keeper sets the numbers" "$(post $J/dotood2.jar /tosov -d action=year --data-urlencode "planned=16,000" -d funds=13000 --data-urlencode "note=ЭСЯ-ны дэмжлэг")" "ok=budget_year"
has "…and they are public" "$(curl -s -H "$P" $B/tosov)" "¥16,000"
hasnt "…and the old note field is gone" "$(get $J/dotood2.jar /tosov)" 'name="note"'
BID=$(npx wrangler d1 execute mnsa-db --local --json --command "SELECT id FROM budget_items WHERE item='Цаас, A4 багц'" 2>/dev/null | grep -o '"id": *[0-9]*' | grep -o '[0-9]*$')
has "only the keeper removes a line" "$(post $J/president.jar /tosov -d action=remove -d id=$BID)" "err=denied"
has "the keeper removes it" "$(post $J/dotood2.jar /tosov -d action=remove -d id=$BID --data-urlencode "reason=Давхар орсон")" "ok=budget_removed"
hasnt "…it leaves the public table" "$(curl -s -H "$P" $B/tosov)" "Цаас, A4 багц"
pg=$(get $J/gadaad.jar /tosov)
has "…but the staff page keeps it, with who and why" "$pg" "Давхар орсон"
has "…under removed lines" "$pg" "Хассан мөрүүд"
has "removing twice is refused" "$(post $J/dotood2.jar /tosov -d action=remove -d id=$BID)" "err=denied"
has "the audit log records it" "$(get $J/president.jar '/burtgel?cat=budget')" "Төсвөөс мөр хассан"
has "a bought line can't be dated in the future" "$(curl -s -b $J/dotood2.jar -H "$S" -H "$O" -X POST -d action=add -d kind=spent -d date=$LATER -d item=x -d qty=1 -d unit=1 $B/tosov)" "Ирээдүйн огноо"
has "the keeper lists a purchase to make, dated ahead" "$(post $J/dotood2.jar /tosov -d action=add -d kind=planned -d state=can -d date=$LATER --data-urlencode "item=Шагналын медаль" --data-urlencode "purpose=Спортын өдөр" -d qty=12 -d unit=12)" "ok=budget_planned"
pb=$(curl -s -H "$P" $B/tosov)
has "…it is public as planned" "$pb" "Шагналын медаль"
has "…with its total (12 × 12)" "$pb" "¥144.00"
has "…but not spent: the sum hasn't moved" "$pb" "¥775.10"
PID=$(npx wrangler d1 execute mnsa-db --local --json --command "SELECT id FROM budget_items WHERE item='Шагналын медаль'" 2>/dev/null | grep -o '"id": *[0-9]*' | grep -o '[0-9]*$')
has "only the keeper changes its state" "$(post $J/board.jar /tosov -d action=state -d id=$PID -d state=cannot)" "err=denied"
has "the keeper postpones it" "$(post $J/dotood2.jar /tosov -d action=state -d id=$PID -d state=postponed)" "ok=budget_state"
has "…in the audit log" "$(get $J/president.jar '/burtgel?cat=budget')" "Төлөвлөсний байдлыг өөрчилсөн"
has "the state menu saves in the background, without reloading the page" "$(curl -s -b $J/dotood2.jar -H "$S" -H "$O" -H "Accept: application/json" -X POST -d action=state -d id=$PID -d state=can $B/tosov)" '{"ok":true}'
check "…and refuses someone else with a 403" "$(curl -s -o /dev/null -w '%{http_code}' -b $J/board.jar -H "$S" -H "$O" -H "Accept: application/json" -X POST -d action=state -d id=$PID -d state=can $B/tosov)" 403
has "a made-up state is refused" "$(post $J/dotood2.jar /tosov -d action=state -d id=$PID -d state=maybe)" "err=denied"
has "only the keeper marks it bought" "$(post $J/president.jar /tosov -d action=confirm -d id=$PID -d qty=10 -d unit=11 -d date=$TODAY)" "err=denied"
has "marking it bought needs a real date" "$(post $J/dotood2.jar /tosov -d action=confirm -d id=$PID -d qty=10 -d unit=11 -d date=$LATER)" "err=budget_confirm_invalid"
has "the keeper marks it bought, at the real price" "$(post $J/dotood2.jar /tosov -d action=confirm -d id=$PID -d qty=10 --data-urlencode "unit=11.50" -d date=$TODAY)" "ok=budget_bought"
pb=$(curl -s -H "$P" $B/tosov)
has "…now it counts as spent (10 × 11.50)" "$pb" "¥115.00"
has "…and the spent sum moves" "$pb" "¥890.10"
has "a bought line can't be marked bought again" "$(post $J/dotood2.jar /tosov -d action=confirm -d id=$PID -d qty=1 -d unit=1 -d date=$TODAY)" "err=denied"
has "the audit log keeps plan and purchase" "$(get $J/president.jar '/burtgel?cat=budget')" "Худалдаж авсан гэж тэмдэглэсэн"
has "the old «Байгаа / Хандиваар» kinds are gone: such a post is a plain bought line" "$(post $J/dotood2.jar /tosov -d action=add -d kind=donated -d date=$TODAY --data-urlencode "item=Аарц" -d qty=2 -d unit=3)" "ok=budget_added"
has "the President relieves the keeper" "$(post $J/president.jar /gishuud -d action=budget_off -d user=4 -d back=/gishuud/4)" "ok=budget_keeper_off"
has "…who can no longer add" "$(post $J/dotood2.jar /tosov -d action=add -d date=$TODAY -d item=x -d qty=1 -d unit=1)" "err=denied"
check "the staff budget page doesn't exist on the public host" "$(curl -s -o /dev/null -w '%{http_code}' -H "$P" $B/dep/tosov)" 404

echo "── money (Санхүү) — staff only"
check "the money page is not on the public site" "$(curl -s -o /dev/null -w '%{http_code}' -H "$P" $B/sanhuu)" 404
has "the President names a keeper for money" "$(post $J/president.jar /gishuud -d action=budget_on -d user=8 -d back=/gishuud/8)" "ok=budget_keeper"
TODAY=$(TZ=Asia/Shanghai date +%Y-%m-%d)
loc=$(post $J/media.jar /sanhuu/shine -d kind=reimburse -d dept=media -d date=$TODAY -d currency=CNY -d pay_method=wechat -d receipts=yes -d receipts_count=2 \
  --data-urlencode "event=Соёлын өдөрлөг" --data-urlencode "payee_name=С. Хулан" --data-urlencode "payee_account=wxid_hulan" \
  --data-urlencode "line_item=Хэвлэмэл плакат" -d line_qty=2 --data-urlencode "line_unit=45.50" -d line_note= \
  --data-urlencode "line_item=Скоч" -d line_qty=1 -d line_unit=10 -d line_note= \
  -d line_item= -d line_qty=1 -d line_unit= -d line_note=)
FID=$(echo "$loc" | grep -o 'sanhuu/[0-9]*' | grep -o '[0-9]*')
has "a дарга asks to be paid back" "$loc" "ok=money_created"
pg=$(get $J/media.jar /sanhuu/$FID)
has "…numbered in the year's money series" "$pg" "МОХ-САН/2627/001"
has "…the total is the server's (2 × 45.50 + 10)" "$pg" "¥101"
has "…waiting on the keeper first" "$pg" "Санхүү хариуцсан гишүүн шийдвэрлэнэ"
has "…the requester sees the WeChat ID" "$pg" "wxid_hulan"
check "another member can't open it" "$(code $J/gadaad.jar /sanhuu/$FID)" 404
check "the board can read it" "$(code $J/board.jar /sanhuu/$FID)" 200
hasnt "…but not the WeChat ID" "$(get $J/board.jar /sanhuu/$FID)" "wxid_hulan"
has "the board can't decide" "$(post $J/board.jar /sanhuu/$FID -d action=approve)" "err=denied"
has "nor the President before the keeper" "$(post $J/president.jar /sanhuu/$FID -d action=approve)" "err=denied"
has "the keeper's queue shows it" "$(get $J/media2.jar /sanhuu)" "Таны шийдвэр хүлээж буй"
has "the keeper approves" "$(post $J/media2.jar /sanhuu/$FID -d action=approve)" "ok=money_approved"
has "…then the President" "$(post $J/president.jar /sanhuu/$FID -d action=approve)" "ok=money_approved"
has "nobody but the keeper records the payment" "$(post $J/president.jar /sanhuu/$FID -d action=record -d amount=101 -d paid_on=$TODAY)" "err=denied"
has "the keeper records the money given" "$(post $J/media2.jar /sanhuu/$FID -d action=record -d amount=101 -d paid_on=$TODAY)" "ok=money_paid"
has "…the year's money out" "$(get $J/president.jar /sanhuu)" "−¥101"
has "the requester adds a receipt photo" "$(curl -s -o /dev/null -w "%{redirect_url}" -b $J/media.jar -H "$S" -H "$O" -F action=receipt -F "file=@$J/stamp.png;type=image/png" $B/sanhuu/$FID)" "ok=receipt_added"
RCP=$(get $J/media.jar /sanhuu/$FID | grep -o "sanhuu/$FID/barimt/[0-9]*" | head -1)
check "…shown to the requester" "$(curl -s -o /dev/null -w '%{http_code} %{content_type}' -b $J/media.jar -H "$S" $B/$RCP)" "200 image/png"
check "…never to another member" "$(code $J/gadaad.jar /$RCP)" 404
check "…nor through the public photo route" "$(curl -s -o /dev/null -w '%{http_code}' -H "$P" $B/$RCP)" 404
pr=$(get $J/media.jar /sanhuu/$FID/hevleh)
has "it prints on the paper form" "$pr" "САНХҮҮГИЙН ХҮСЭЛТИЙН МАЯГТ"
has "…the kind ticked" "$pr" "☒ Гарсан зардал нөхөн авах"
has "…and the money recorded" "$pr" "Олгосон дүн"
loc=$(post $J/dotood2.jar /sanhuu/shine -d kind=income -d dept=dotood -d date=$TODAY -d currency=MNT -d receipts=no --data-urlencode "event=Хураамж" --data-urlencode "line_item=Гишүүдийн хураамж" -d line_qty=20 -d line_unit=5000)
IID=$(echo "$loc" | grep -o 'sanhuu/[0-9]*' | grep -o '[0-9]*')
has "a member records income, in tögrög" "$(get $J/dotood2.jar /sanhuu/$IID)" "₮100,000"
has "saying no needs a reason" "$(post $J/media2.jar /sanhuu/$IID -d action=reject)" "err=comment"
has "the keeper says no, with the reason" "$(post $J/media2.jar /sanhuu/$IID -d action=reject --data-urlencode "comment=Дансны хуулга хавсаргана уу")" "ok=money_rejected"
has "…the requester reads why" "$(get $J/dotood2.jar /sanhuu/$IID)" "Дансны хуулга хавсаргана уу"
loc=$(post $J/media2.jar /sanhuu/shine -d kind=advance -d dept=media -d date=$TODAY -d currency=CNY -d receipts=no --data-urlencode "event=Спортын өдөр" --data-urlencode "line_item=Ус" -d line_qty=24 -d line_unit=2)
KID=$(echo "$loc" | grep -o 'sanhuu/[0-9]*' | grep -o '[0-9]*')
has "the keeper's own request skips the keeper" "$(get $J/media2.jar /sanhuu/$KID)" "Тэргүүн шийдвэрлэнэ"
has "…and the keeper can't approve it" "$(post $J/media2.jar /sanhuu/$KID -d action=approve)" "err=denied"
loc=$(post $J/dotood2.jar /sanhuu/shine -d kind=advance -d dept=dotood -d date=$TODAY -d currency=CNY -d receipts=no --data-urlencode "event=Туршилт" --data-urlencode "line_item=x" -d line_qty=1 -d line_unit=1)
CID2=$(echo "$loc" | grep -o 'sanhuu/[0-9]*' | grep -o '[0-9]*')
has "the requester can withdraw a request" "$(post $J/dotood2.jar /sanhuu/$CID2 -d action=cancel)" "ok=money_cancelled"
has "a request with no lines is refused" "$(curl -s -b $J/dotood2.jar -H "$S" -H "$O" -X POST -d kind=advance -d date=$TODAY -d currency=CNY --data-urlencode "event=x" $B/sanhuu/shine)" "Дор хаяж нэг мөр"
has "the audit log keeps it" "$(get $J/president.jar '/burtgel?cat=finance')" "Мөнгө олгосныг бүртгэсэн"
has "the President relieves the money keeper" "$(post $J/president.jar /gishuud -d action=budget_off -d user=8 -d back=/gishuud/8)" "ok=budget_keeper_off"

echo "── safety"
J4=$(mktemp -d); login president@demo.test $J4/p.jar
loc=$(curl -s -o /dev/null -w '%{redirect_url}' -b $J4/p.jar -H "$S" "$B/nevtreh?next=/%09/evil.example")
hasnt "login never sends you to another site (tab trick)" "$loc" "evil.example"
check "jobs never reach the public site" "$(curl -s -o /dev/null -w '%{http_code}' -H "$P" $B/ajil)" 404

echo "── deleting documents"
loc=$(post $J/dotood2.jar /barimt/shine -d "type=albn-bichig&dept=dotood&visibility=staff&then=save" \
  --data-urlencode "title=Хэрэггүй болсон ноорог" --data-urlencode "f_recipient=Хэн нэгэн" --data-urlencode "f_body=Туршилт")
DID=$(echo "$loc" | grep -o 'barimt/[0-9]*' | grep -o '[0-9]*')
has "a draft shows the delete button to its author" "$(get $J/dotood2.jar /barimt/$DID)" 'value="delete"'
hasnt "…not to its дарга" "$(get $J/dotood.jar /barimt/$DID)" 'value="delete"'
has "…who can't delete it either" "$(post $J/dotood.jar /barimt/$DID -d action=delete)" "err=denied"
has "the author deletes it" "$(post $J/dotood2.jar /barimt/$DID -d action=delete)" "ok=deleted"
check "…and it is gone" "$(code $J/dotood2.jar /barimt/$DID)" 404
has "an approved document can't be deleted that way" "$(post $J/president.jar /barimt/$RID -d action=delete)" "err=denied"

# A series of four: the President's own releases are approved (and numbered) on submit.
for n in 2 3 4; do
  loc=$(post $J/president.jar /barimt/shine -d "type=choloolol&dept=udirdlaga&visibility=staff&then=submit" --data-urlencode "title=Чөлөөлөх тухай $n" \
    --data-urlencode "f_person=Туршилт $n" --data-urlencode "f_position=Хэлтсийн дарга" --data-urlencode "f_department=Дотоод хэлтэс" \
    -d "f_term_start=2025-09-28&f_request_date=2025-10-27&f_effective_date=2025-10-27")
  eval "G$n=$(echo "$loc" | grep -o 'barimt/[0-9]*' | grep -o '[0-9]*')"
done
has "the series runs ГЦ/001…004" "$(get $J/president.jar /barimt/$G4)" "МОХ-УД/2627/ГЦ/004"
hasnt "a member can't ask to delete an approved one" "$(get $J/dotood2.jar /barimt/$G3)" 'value="delete_request"'
has "…and is refused if they try" "$(post $J/dotood2.jar /barimt/$G3 -d action=delete_request --data-urlencode "comment=x")" "err=denied"
pg=$(get $J/president.jar /barimt/$G3)
has "the President sees what would move" "$pg" "МОХ-УД/2627/ГЦ/004</span> → <span class=\"num\">МОХ-УД/2627/ГЦ/003"
has "asking needs a reason" "$(post $J/president.jar /barimt/$G3 -d action=delete_request)" "err=comment"
has "the President asks" "$(post $J/president.jar /barimt/$G3 -d action=delete_request --data-urlencode "comment=Давхардсан баримт")" "ok=delete_requested"
has "…a second request is refused" "$(post $J/dev.jar /barimt/$G3 -d action=delete_request --data-urlencode "comment=x")" "err=conflict"
has "the request is on the document" "$(get $J/legal.jar /barimt/$G3)" "Устгах хүсэлт хүлээгдэж байна"
has "the maintainer is the same side: can't confirm" "$(post $J/dev.jar /barimt/$G3 -d action=delete_confirm)" "err=denied"
has "…nor can the President twice" "$(post $J/president.jar /barimt/$G3 -d action=delete_confirm)" "err=denied"
check "still there" "$(code $J/president.jar /barimt/$G3)" 200
has "Legal confirms: deleted" "$(post $J/legal.jar /barimt/$G3 -d action=delete_confirm)" "ok=deleted_official"
check "…gone" "$(code $J/president.jar /barimt/$G3)" 404
pg=$(get $J/president.jar /barimt/$G4)
has "ГЦ/004 became ГЦ/003" "$pg" 'class="num">МОХ-УД/2627/ГЦ/003'
hasnt "…no ГЦ/004 any more" "$pg" 'class="num">МОХ-УД/2627/ГЦ/004'
has "…and its history says so" "$pg" "Өмнө нь МОХ-УД/2627/ГЦ/004 дугаартай байсан"
loc=$(post $J/president.jar /barimt/shine -d "type=choloolol&dept=udirdlaga&visibility=staff&then=submit" --data-urlencode "title=Чөлөөлөх тухай 5" \
  --data-urlencode "f_person=Туршилт 5" --data-urlencode "f_position=Хэлтсийн дарга" --data-urlencode "f_department=Дотоод хэлтэс" \
  -d "f_term_start=2025-09-28&f_request_date=2025-10-27&f_effective_date=2025-10-27")
G5=$(echo "$loc" | grep -o 'barimt/[0-9]*' | grep -o '[0-9]*')
has "the next one continues at ГЦ/004" "$(get $J/president.jar /barimt/$G5)" "МОХ-УД/2627/ГЦ/004"
has "Legal asks to delete ГЦ/002" "$(post $J/legal.jar /barimt/$G2 -d action=delete_request --data-urlencode "comment=Туршилт")" "ok=delete_requested"
has "the President refuses" "$(post $J/president.jar /barimt/$G2 -d action=delete_cancel)" "ok=delete_cancelled"
check "…and it stays" "$(code $J/president.jar /barimt/$G2)" 200
has "…with its number" "$(get $J/president.jar /barimt/$G2)" "МОХ-УД/2627/ГЦ/002"

echo "── help (Тусламж)"
hp=$(get $J/dotood2.jar /tuslamj)
has "every page links to the help" "$(get $J/dotood2.jar /)" 'href="/tuslamj"'
has "help explains how to write a document" "$hp" "Хадгалаад хянуулахаар илгээх"
has "…lists every document type with who approves it" "$hp" "Хэлтсийн дарга → Эрх зүйн хэлтэс → Тэргүүн"
has "…and what the reader may do, by role" "$hp" "Таны эрх — Гишүүн"
has "…a дарга's list says they approve first" "$(get $J/dotood.jar /tuslamj)" "эхэлж хянаж батална"
has "…and names who to contact" "$hp" "техникийн хариуцагч"

echo; echo "RESULT: $pass passed, $fail failed"
