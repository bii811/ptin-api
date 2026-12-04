#!/usr/bin/env bash
# Test: issueIndividualTin (tin4 payload with every field filled with mock data)

BASE="http://202.123.182.165:8080"
HASH_KEY="sYOqApJ8RNnYK4cEREhNzT4D0F1deKc+ZRBIH6u/zW8="

curl -sS --connect-timeout 10 -m 30 -X POST "$BASE/mediate/TaxRIS/issueIndividualTin/ReqTinInfo" \
  -H "Content-Type: application/json" \
  -d "{
    \"ReqTinInfo\": {
      \"HASH_KEY\": \"$HASH_KEY\",
      \"TAXR_GV_NM\": \"Somchai\",
      \"TAXR_FAM_NM\": \"Vongkhamheng\",
      \"GND_TP\": \"M\",
      \"NAT_TP\": \"LA\",
      \"BDAY\": \"19900115\",
      \"TEL_NO\": \"21212345\",
      \"HP_NO\": \"2055123456\",
      \"FAX_NO\": \"21212346\",
      \"EMAIL\": \"somchai@example.com\",
      \"IND_ID\": \"1234567890\",
      \"IND_ID_TP\": \"01\",
      \"FAMB_ISSU_PLC\": \"Vientiane\",
      \"ADDR_SEQNO\": \"1\",
      \"UNIT_NO\": \"5\",
      \"ROAD_NM\": \"Lane Xang Road\",
      \"HOU_NO\": \"123\",
      \"PBOX_NO\": \"1234\",
      \"PUB_OFFI_YN\": \"N\",
      \"IND_BUSN_OPR_YN\": \"N\",
      \"PVT_CO_EMP_YN\": \"Y\",
      \"ETC_JOB_CONT\": \"Freelance consulting\",
      \"DIVD_INC_YN\": \"N\",
      \"RENT_INC_YN\": \"N\",
      \"ETC_INC_CONT\": \"Royalties\",
      \"WORK_TIN\": \"1234567890\",
      \"WORK_ADDR_SEQNO\": \"1\",
      \"WORK_UNIT_NO\": \"7\",
      \"WORK_ROAD_NM\": \"Samsenthai Road\",
      \"WORK_HOU_NO\": \"45\",
      \"BANK_ACC_NO\": \"0123456789012\",
      \"SO_SE_NO\": \"SS1234567\"
    }
  }" | python3 -m json.tool 2>/dev/null || echo "(raw response above)"
