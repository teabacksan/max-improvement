# 최대 개선점 (Max Improvement)

**프로그램이 말없이 꺼지지 않게.**

컴퓨터를 쓰다 보면 프로그램이 아무 말 없이 꺼질 때가 있습니다. 소프트웨어 문제든 하드웨어 문제든, 사용자는 왜 꺼졌는지, 무엇을 하면 되는지 알 수 없습니다.

이 프로젝트는 그 반대를 만들려고 합니다.

1. **실행 전에 점검합니다.** 프로그램을 켤 때나 무거운 기능을 시작할 때, 그 기능에 필요한 하드웨어(메모리, 저장 공간, 그래픽 등)를 먼저 확인합니다.
2. **모자라면 방법을 바꾸거나 묻습니다.** 그냥 꺼지게 두지 않고, 할 수 있는 방식으로 바꾸거나, 안 되는 이유를 쉬운 말로 알려 주고 묻습니다.
3. **PC 상태를 늘 알고 있습니다.** 컴퓨터를 켤 때마다 PC의 상태를 확인해 두어야, 어떤 기능이 이 PC에서 안 되는지 미리 설명할 수 있습니다.

어느 특정 프로그램을 위한 것이 아닙니다. **PC를 그냥 전원만 눌러서 쓰는 분, 직접 관리(메인터넌스)는 하기 어려운 분**을 위한 것입니다.

## 지금 있는 것: PC 상태 확인 (Windows)

- `windows/install.cmd`를 두 번 누르면 설치됩니다(관리자 확인 창에서 '예' 한 번).
- 그 뒤로는 **컴퓨터를 켤 때마다** 전체를 확인하고, **끌 때(종료·다시 시작·절전 시작)와 절전에서 깰 때**는 메모리만 몇 초 안에 기록합니다. 켤 때 지난 사용 시간 동안 잰 메모리의 평균(전체, 쓸 수 있던 양, 프로그램들이 쓰던 양)을 함께 보여 줍니다. 1시간마다처럼 정해진 간격으로는 돌지 않습니다(그러면 PC가 무거워집니다). 읽기만 하고, 아무것도 고치거나 지우지 않습니다.
- 결과는 `C:\ProgramData\PCState\최신상태.txt`에 생깁니다. 맨 위에 신호등과 쉬운 말 요약이 있습니다.
- **네트워크를 쓰지 않습니다.** 결과를 인터넷이나 다른 컴퓨터로 보내지 않고 이 PC에만 둡니다. 앞으로 기능이 늘어나도 앱 업데이트 말고는 네트워크를 절대 쓰지 않습니다.
- **개인 정보는 가립니다.** 따로 설정하지 않아도 PC 이름은 임의의 번호로, 사용자 이름과 사용자 폴더 경로는 `<사용자>`로 바꿔 적습니다. 메모리 덤프, 꺼짐 보고서 원본, 프로그램 기록 파일은 복사하지 않고, 필요한 칸(꺼진 프로그램, 오류 코드)만 적습니다.

```
■ 이 PC의 상태: 노랑 — 주의할 점이 있습니다

[주의] 메모리가 모자랄 때 쓰는 예비 공간(페이지 파일)이 꺼져 있습니다. 큰 작업 중에 프로그램이 바로 꺼질 수 있습니다.
    → 큰 작업 전에는 다른 프로그램을 닫아 주세요. 수리점에 페이지 파일을 켜 달라고 하세요.

이 파일을 수리점이나 잘 아는 분께 보여 주면 아래 '전문가용' 자료로 원인을 더 빨리 찾을 수 있습니다.
```

- 확인하는 것: 램(모듈별 제품·속도), 예비 메모리(페이지 파일), 그래픽 드라이버, 저장장치 건강·온도·오류, 하드웨어 오류 기록, 갑자기 꺼진 기록, 블루스크린, 메모리 부족 경고, 부팅 시간, 모든 프로그램의 꺼짐 기록과 Windows 꺼짐 보고서.
- Windows가 이미 재고 있는 것을 먼저 씁니다: 신뢰성 모니터의 안정성 점수, 장치 관리자에서 문제가 있는 장치, Windows 보안 센터의 백신 상태. 컴퓨터를 켤 때는 저장장치 온도·마모(장치가 알려 주는 한계값 기준), Windows 시스템 파일 상태(DISM 상태 확인), 마지막 시스템 파일 검사(sfc) 결과, 램 검사(Windows 메모리 진단) 결과도 읽습니다. 새로 판단하지 않고 Windows의 값을 쉬운 말로 옮기며, 아무것도 고치지 않습니다.
- 지우기: `windows/uninstall.cmd`.
- 설치 없이 한 번만: `windows/run_collect.cmd` (결과 zip이 바탕화면에 생깁니다).
- 여러 PC 비교: `python windows/비교.py <결과 zip 폴더>` → `비교표.md`.

## 앞으로 할 것

- 프로그램이 기능을 실행하기 전에 이 상태를 읽고, 안 되는 기능을 미리 알려 주는 방법(프로그램 쪽에 붙이는 작은 점검 장치).
- 꺼질 조건이 생기면 끄기 전에 작업을 저장하고 사용자에게 묻는 방법.
- 처음 실행할 때와 한 달에 한 번 하는 더 깊은 점검.
- macOS·Linux.

## 의견을 모읍니다

어떤 의견이든 환영합니다. "이 PC에서 이런 일이 있었다", "이 문구가 어렵다", "이런 것도 확인해 달라", "이건 틀렸다" — 모두 좋습니다. [Issues](../../issues)에 남겨 주세요.

악질적인 내용(욕설, 괴롭힘, 광고·스팸, 남의 개인정보)만 아니면 모두 받습니다.

결과 파일은 개인 정보를 가려서 만들지만, 올리시기 전에 한 번 더 확인해 주세요.

---

## English

**So that programs don't just shut down without a word.**

When a program crashes, users rarely learn why or what to do. This project aims for the opposite: check the hardware a feature needs **before** it runs, change the approach or **ask** when something is short, and always **know the PC's state** so the user can be told in plain words which features won't work on this PC.

It is not for any one program. It is for people who just press the power button and can't do their own PC maintenance.

**Now:** a read-only Windows PC state checker. `windows/install.cmd` (one admin prompt) registers a full check at every startup and a few-second memory record at shutdown, restart, sleep and wake (no fixed-interval runs, which would slow the PC down). At startup it shows the memory averages from the previous session (total, available, used by programs). The result starts with a traffic light and plain-language advice, followed by an expert section. It reads what Windows already measures first (Reliability Monitor stability index, Device Manager problem devices, Security Center antivirus state).

**No network use.** Results are never sent to the internet or another computer; they stay on this PC. However the tool grows, it will never use the network except for app updates.

**Personal information is hidden by default.** The PC name becomes a random number, user names and user folder paths become `<사용자>` (user), and memory dumps, crash report originals and program logs are never copied — only the needed fields (crashed program, error code) are written.

**Feedback wanted.** Any opinion is welcome in [Issues](../../issues), unless it is abusive (insults, harassment, ads/spam, other people's personal data). Results are anonymized, but please check them once more before attaching.
