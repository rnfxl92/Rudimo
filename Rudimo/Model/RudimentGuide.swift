import Foundation

/// What a built-in rudiment is and how to practise it, shown under its notation.
struct RudimentGuide: Equatable, Sendable {
    /// What the rudiment is: its structure in a sentence or two.
    let summary: String
    /// How to play it: stick heights, motion and the sound to aim for.
    let technique: String
    /// How to practise it, a common mistake, or where it is used.
    let practice: String
}

extension Rudiment {
    /// Built-in rudiments have a guide; ones the user made don't.
    var guide: RudimentGuide? { RudimentGuides.byID[id] }
}

/// Guides for the built-in library, keyed by `Rudiment.id`.
///
/// Each text describes its pattern as `RudimentLibrary` writes it (which hand leads, where the accent
/// falls, how long a group lasts), so a changed pattern needs its guide checked. The Korean text is
/// the String Catalog key, which is read as a format string: keep `%` and double quotes out of it.
enum RudimentGuides {
    // Drills that differ only in where the accent sits share their playing and practice notes.
    private static let sixteenthAccentTechnique = String(localized: "악센트는 스틱을 높게 들어서, 나머지 음은 낮게 쳐요. 힘을 더 주지 말고 스틱 높이의 차이로 소리 크기의 차이를 만들어요.")
    private static let sixteenthAccentPractice = String(localized: "악센트 없는 음이 덩달아 커지지 않게 주의하세요. 박마다 시작하는 손이 바뀌어 양손이 번갈아 악센트를 쳐요.")
    private static let tripletAccentTechnique = String(localized: "악센트는 높게, 나머지 두 음은 낮게 쳐요. 손은 계속 번갈아 치고, 박마다 악센트를 치는 손이 바뀌어요.")
    private static let tripletAccentPractice = String(localized: "악센트 때문에 셋잇단음 세 음의 간격이 흔들리지 않게 하세요. 하나, 둘, 셋을 소리 내어 세면 도움이 돼요.")
    private static let doubleAccentTechnique = String(localized: "악센트 두 음은 같은 높이에서 같은 크기로 치고 나머지는 낮게 쳐요. 같은 손으로 치는 다음 음이 낮은 음일 때만 스틱을 낮춰요.")
    private static let doubleAccentPractice = String(localized: "두 악센트 가운데 하나가 약해지거나 서두르기 쉬워요. 느린 템포에서 두 악센트의 크기를 맞추고 모든 음의 간격이 고른지 확인한 뒤 속도를 올리세요.")

    static let byID: [String: RudimentGuide] = [
        // MARK: Roll rudiments
        "builtin.single-stroke-roll": RudimentGuide(
            summary: String(localized: "오른손과 왼손을 한 번씩 번갈아 치는 가장 기본적인 롤이에요. 다른 모든 루디먼트의 바탕이 돼요."),
            technique: String(localized: "두 손의 스틱 높이와 소리 크기를 똑같이 맞춰요. 손목으로 치고, 스틱이 튀어 오르는 반동을 막지 않아요."),
            practice: String(localized: "메트로놈에 맞춰 느리게 시작해 조금씩 템포를 올리세요. 좌우 전환으로 왼손부터 시작하는 연습도 함께 하세요.")),
        "builtin.single-stroke-four": RudimentGuide(
            summary: String(localized: "싱글 스트로크 네 번을 한 묶음으로 치는 롤이에요. 반 박 안에 빠른 세 음을 치고 엇박(&)에서 악센트가 붙은 네 번째 음으로 끝나요."),
            technique: String(localized: "앞의 세 음은 낮고 가볍게, 네 번째 음만 높게 들어서 쳐요. 악센트를 친 손이 스틱을 낮춰 다음 묶음의 첫 음을 쳐요."),
            practice: String(localized: "세 음이 뭉개지지 않게 느린 템포에서 하나씩 또렷하게 치세요. 묶음마다 시작하는 손이 바뀌는 점에 익숙해지세요.")),
        "builtin.single-stroke-seven": RudimentGuide(
            summary: String(localized: "싱글 스트로크 일곱 번을 한 묶음으로 치는 롤이에요. 한 박에 여섯 음(6잇단음)을 치고 다음 박에 악센트로 끝나요."),
            technique: String(localized: "여섯 음은 낮고 고르게, 일곱 번째 음은 높게 쳐요. 첫 음을 친 손이 악센트도 치고, 다음 묶음은 반대 손으로 시작해요."),
            practice: String(localized: "여섯 음을 하나부터 여섯까지 세며 박 안에 고르게 채우세요. 악센트가 다음 박의 첫머리에 정확히 떨어져야 해요.")),
        "builtin.multiple-bounce-roll": RudimentGuide(
            summary: String(localized: "스틱을 눌러 여러 번 튀기는 버즈를 좌우로 이어 붙이는 롤이에요. 끊김 없이 길게 이어지는 소리를 만들어요."),
            technique: String(localized: "스틱을 살짝 눌러 여러 번 튀게 하고, 그 소리가 끝나기 전에 반대 손을 얹어요. 손에 힘을 빼야 잘 튀어요."),
            practice: String(localized: "손이 바뀌는 자리에서 소리가 끊기거나 커지지 않는지 들어 보세요. 템포가 느릴수록 버즈 하나를 더 길게 끌어야 해요.")),
        "builtin.triple-stroke-roll": RudimentGuide(
            summary: String(localized: "한 손으로 세 번씩 치며 손을 바꾸는 롤이에요. 한 박에 RRR LLL 여섯 음이 들어가요."),
            technique: String(localized: "첫 음은 손목으로 치고 둘째와 셋째 음은 반동을 살려 이어 가요. 세 음의 크기가 점점 줄어들지 않게 해요."),
            practice: String(localized: "셋째 음이 가장 약해지기 쉬워요. 느린 템포에서 셋째 음을 일부러 또렷하게 치며 연습하세요.")),
        "builtin.double-stroke-open-roll": RudimentGuide(
            summary: String(localized: "한 손으로 두 번씩 치며 손을 바꾸는 롤이에요(RRLL). Five Stroke Roll 같은 롤 루디먼트들의 바탕이 돼요."),
            technique: String(localized: "첫 음은 손목으로 치고 둘째 음은 반동을 받아 손가락으로 받쳐 줘요. 두 음의 크기가 같아야 해요."),
            practice: String(localized: "둘째 음이 약해지기 쉬우니 느린 템포에서 둘째 음을 조금 더 세게 쳐 보세요. 빨라지면 손목 한 번에 두 음이 나와요.")),
        "builtin.five-stroke-roll": RudimentGuide(
            summary: String(localized: "더블 스트로크 두 번에 악센트 한 음을 붙인 다섯 타 롤이에요. 박마다 시작하는 손이 바뀌어요."),
            technique: String(localized: "앞의 네 음은 낮게 굴리고 다섯 번째 음을 높게 쳐요. 악센트는 따로 떨어진 음이 아니라 롤의 끝이에요."),
            practice: String(localized: "악센트는 각 박의 엇박(&)에 와요. 악센트 자리를 먼저 익힌 뒤 그 앞에 더블 스트로크를 채워 넣으세요.")),
        "builtin.six-stroke-roll": RudimentGuide(
            summary: String(localized: "악센트 두 음 사이에 더블 스트로크 두 번을 넣은 여섯 타 롤이에요. 한 박 안에서 악센트 - 더블 - 더블 - 악센트 순서로 쳐요."),
            technique: String(localized: "첫 음과 마지막 음은 높게, 가운데 네 음은 두 배 빠르게 낮게 굴려요. 두 악센트는 서로 다른 손으로 쳐요."),
            practice: String(localized: "마지막 악센트와 다음 박의 첫 악센트가 바로 이어지니 두 음의 크기를 맞추세요. 좌우 전환으로 왼손 시작도 연습하세요.")),
        "builtin.seven-stroke-roll": RudimentGuide(
            summary: String(localized: "더블 스트로크 세 번에 악센트 한 음을 붙인 일곱 타 롤이에요. 여기서는 한 박에 여섯 음(6잇단음)을 굴리고 다음 박에 악센트를 쳐요."),
            technique: String(localized: "여섯 음을 낮고 고르게 굴리고 일곱 번째 음을 높게 쳐요. 악보대로 왼손으로 시작하면 첫 악센트가 오른손에 와요."),
            practice: String(localized: "악센트가 박의 첫머리에 정확히 떨어지는지 메트로놈으로 확인하세요. 묶음마다 시작하는 손이 바뀌어요.")),
        "builtin.nine-stroke-roll": RudimentGuide(
            summary: String(localized: "더블 스트로크 네 번에 악센트 한 음을 붙인 아홉 타 롤이에요. 한 박을 가득 채워 굴린 뒤 다음 박에 악센트를 쳐요."),
            technique: String(localized: "여덟 음을 낮고 고르게 굴리고 아홉 번째 음을 높게 쳐요. 롤에서 악센트로 넘어갈 때 틈이 생기지 않게 해요."),
            practice: String(localized: "16분음표 네 자리(1 e & a)마다 더블 스트로크를 하나씩 얹는다고 생각하면 박이 흔들리지 않아요. 묶음마다 시작하는 손이 바뀌어요.")),
        "builtin.ten-stroke-roll": RudimentGuide(
            summary: String(localized: "더블 스트로크 네 번 뒤에 악센트 두 음을 연달아 치는 열 타 롤이에요. 끝의 두 악센트는 양손으로 한 번씩 쳐요."),
            technique: String(localized: "여덟 음을 낮게 굴리고 마지막 두 음을 높게 쳐요. 두 악센트의 크기가 같아야 해요."),
            practice: String(localized: "두 악센트는 둘째 박의 첫 두 16분음표 자리에 와요. 서두르지 않게 주의하고, 좌우 전환으로 왼손 시작도 연습하세요.")),
        "builtin.eleven-stroke-roll": RudimentGuide(
            summary: String(localized: "더블 스트로크 다섯 번에 악센트 한 음을 붙인 열한 타 롤이에요. 롤이 다음 박으로 조금 넘어간 뒤 악센트로 끝나요."),
            technique: String(localized: "열 음을 낮게 굴리고 열한 번째 음을 높게 쳐요. 악센트는 박의 첫머리가 아니라 그다음 16분음표 자리(e)에 와요."),
            practice: String(localized: "악센트 자리가 헷갈리면 먼저 더블 스트로크 다섯 번만 세어 보세요. 묶음마다 시작하는 손이 바뀌어요.")),
        "builtin.thirteen-stroke-roll": RudimentGuide(
            summary: String(localized: "더블 스트로크 여섯 번에 악센트 한 음을 붙인 열세 타 롤이에요. 한 박 반을 굴린 뒤 악센트로 끝나요."),
            technique: String(localized: "열두 음을 낮게 굴리고 열세 번째 음을 높게 쳐요. 악센트는 둘째 박의 엇박(&)에 와요."),
            practice: String(localized: "롤이 길어서 뒤쪽 더블 스트로크가 약해지기 쉬우니 끝까지 같은 크기로 굴리세요. 좌우 전환으로 왼손 시작도 연습하세요.")),
        "builtin.fifteen-stroke-roll": RudimentGuide(
            summary: String(localized: "더블 스트로크 일곱 번에 악센트 한 음을 붙인 열다섯 타 롤이에요. 두 박을 거의 다 굴리고 마지막 16분음표 자리에서 악센트로 끝나요."),
            technique: String(localized: "열네 음을 낮게 굴리고 열다섯 번째 음을 높게 쳐요. 악센트를 친 손이 다음 박의 첫머리에 그대로 다음 롤을 시작해요."),
            practice: String(localized: "롤이 길어도 박을 놓치지 않게 박의 첫머리마다 메트로놈 소리를 확인하세요. 묶음마다 시작하는 손이 바뀌어요.")),
        "builtin.seventeen-stroke-roll": RudimentGuide(
            summary: String(localized: "더블 스트로크 여덟 번에 악센트 한 음을 붙인 열일곱 타 롤이에요. 두 박을 가득 채워 굴리고 셋째 박에 악센트를 쳐요."),
            technique: String(localized: "열여섯 음을 낮고 고르게 굴리고 열일곱 번째 음을 높게 쳐요. 팔에 힘이 들어가지 않게 손목과 손가락으로 굴려요."),
            practice: String(localized: "세 박이 한 묶음이라는 점에 주의해서 하나, 둘, 셋으로 세세요. 좌우 전환으로 왼손 시작도 연습하세요.")),

        // MARK: Diddle rudiments
        "builtin.single-paradiddle": RudimentGuide(
            summary: String(localized: "싱글 스트로크 두 번에 더블 스트로크 한 번을 붙인 패턴이에요(RLRR LRLL). 한 묶음이 끝날 때마다 시작하는 손이 바뀌어요."),
            technique: String(localized: "첫 음만 높게 들어 악센트를 주고 나머지 세 음은 낮게 쳐요. 더블 스트로크의 둘째 음이 약해지지 않게 해요."),
            practice: String(localized: "느린 템포에서 악센트와 낮은 음의 높이 차이를 크게 만든 뒤 속도를 올리세요. 드럼 세트에서는 필인과 그루브에 두루 쓰여요.")),
        "builtin.double-paradiddle": RudimentGuide(
            summary: String(localized: "싱글 스트로크 네 번에 더블 스트로크 한 번을 붙인 여섯 음 패턴이에요(RLRLRR LRLRLL). 6잇단음에 잘 맞아요."),
            technique: String(localized: "첫 음에 악센트를 주고 나머지 다섯 음은 낮게 쳐요. 묶음마다 시작하는 손이 바뀌어요."),
            practice: String(localized: "여섯 음을 하나부터 여섯까지 세며 고르게 치세요. 싱글 스트로크가 네 번 이어져 더블 스트로크 자리를 놓치기 쉬워요.")),
        "builtin.triple-paradiddle": RudimentGuide(
            summary: String(localized: "싱글 스트로크 여섯 번에 더블 스트로크 한 번을 붙인 여덟 음 패턴이에요. 두 박마다 시작하는 손이 바뀌어요."),
            technique: String(localized: "첫 음에만 악센트를 주고 나머지는 낮고 고르게 쳐요. 끝의 더블 스트로크를 친 뒤에는 반대 손으로 다음 묶음을 시작해요."),
            practice: String(localized: "두 박을 한 묶음으로 세면 더블 스트로크 자리를 놓치지 않아요. 악센트가 두 박에 한 번만 온다는 점도 확인하세요.")),
        "builtin.single-paradiddle-diddle": RudimentGuide(
            summary: String(localized: "싱글 스트로크 두 번에 더블 스트로크 두 번을 붙인 여섯 음 패턴이에요(RLRRLL). 여기서는 오른손 시작과 왼손 시작을 한 박씩 번갈아 쳐요."),
            technique: String(localized: "첫 음에 악센트를 주고 나머지 다섯 음은 낮고 고르게 쳐요. 마지막 더블 스트로크를 친 손이 다음 박의 악센트도 쳐요."),
            practice: String(localized: "더블 스트로크 두 번이 뭉개지지 않게 느린 템포에서 한 음씩 또렷하게 치세요. 빠른 6잇단음 필인으로 많이 쓰여요.")),

        // MARK: Flam rudiments
        "builtin.flam": RudimentGuide(
            summary: String(localized: "본음 바로 앞에 반대 손의 작은 장식음을 붙여 소리를 두껍게 만드는 주법이에요. 모든 플램 루디먼트의 기본이에요."),
            technique: String(localized: "장식음을 치는 손은 낮게, 본음을 치는 손은 높게 들고 함께 내려요. 낮은 스틱이 먼저 닿아 장식음이 살짝 앞서요."),
            practice: String(localized: "두 음이 완전히 겹치거나 너무 벌어지지 않게 간격을 들어 보세요. 친 뒤에는 두 손의 높낮이를 바꿔 다음 플램을 준비해요.")),
        "builtin.flam-accent": RudimentGuide(
            summary: String(localized: "셋잇단음의 첫 음마다 플램을 붙인 패턴이에요. 본음은 계속 양손을 번갈아 치고, 박마다 플램을 치는 손이 바뀌어요."),
            technique: String(localized: "플램이 붙은 첫 음은 높게, 뒤의 두 음은 낮게 쳐요. 셋째 음을 친 손이 곧바로 다음 플램의 장식음을 쳐요."),
            practice: String(localized: "먼저 플램 없이 첫 음에 악센트만 넣어 셋잇단음을 고르게 만드세요. 그다음 악센트 앞에 장식음을 붙여요.")),
        "builtin.flam-tap": RudimentGuide(
            summary: String(localized: "플램을 친 손으로 낮고 여린 음(탭)을 한 번 더 치는 패턴이에요. 손 순서만 보면 RR LL 더블 스트로크에 플램을 얹은 모양이에요."),
            technique: String(localized: "플램의 본음은 높게, 이어지는 탭은 낮게 쳐요. 탭을 친 손은 낮게 머물러 다음 플램의 장식음을 쳐요."),
            practice: String(localized: "한 손이 본음, 탭, 장식음을 연달아 세 번 쳐요. 한 손씩 따로 그 세 음(높게 - 낮게 - 낮게)을 연습하면 빨리 늘어요.")),
        "builtin.flamacue": RudimentGuide(
            summary: String(localized: "플램으로 시작해 둘째 음에 악센트를 주고 다음 박의 플램으로 끝나는 다섯 음 패턴이에요. 악센트가 첫 음이 아닌 둘째 음에 와요."),
            technique: String(localized: "첫 플램은 가볍게 치고 둘째 음을 높은 위치에서 크게 쳐요. 셋째와 넷째 음은 낮게 치고 마지막 플램도 가볍게 마무리해요."),
            practice: String(localized: "둘째 음의 악센트 때문에 박의 첫머리가 흔들리기 쉬워요. 메트로놈에 맞춰 세며 치고, 좌우 전환으로 왼손 시작도 연습하세요.")),
        "builtin.flam-paradiddle": RudimentGuide(
            summary: String(localized: "Single Paradiddle의 첫 음에 플램을 붙인 패턴이에요. Flamadiddle이라고도 불러요."),
            technique: String(localized: "플램이 붙은 첫 음만 높게, 나머지 세 음은 낮게 쳐요. 더블 스트로크를 친 손이 곧바로 다음 플램의 장식음을 쳐요."),
            practice: String(localized: "먼저 플램 없이 Single Paradiddle을 고르게 만든 뒤 장식음을 붙이세요. 장식음이 본음보다 커지지 않게 주의해요.")),
        "builtin.single-flammed-mill": RudimentGuide(
            summary: String(localized: "플램을 친 손으로 한 번 더 치고 싱글 스트로크 두 번을 잇는 패턴이에요(RRLR LLRL). 묶음의 첫 음에 플램과 악센트가 와요."),
            technique: String(localized: "플램이 붙은 첫 음은 높게, 나머지 세 음은 낮게 쳐요. 넷째 음을 친 손이 곧바로 다음 플램의 장식음을 쳐요."),
            practice: String(localized: "첫 두 음을 같은 손으로 치는 부분이 Flam Tap과 같아요. Flam Tap이 편해진 뒤에 연습하면 쉬워요.")),
        "builtin.flam-paradiddle-diddle": RudimentGuide(
            summary: String(localized: "Single Paradiddle-Diddle의 첫 음에 플램을 붙인 여섯 음 패턴이에요. 박마다 시작하는 손이 바뀌어요."),
            technique: String(localized: "플램이 붙은 첫 음은 높게, 뒤의 다섯 음은 낮게 쳐요. 마지막 더블 스트로크를 친 손이 다음 플램의 본음을 쳐요."),
            practice: String(localized: "더블 스트로크 바로 뒤에 같은 손으로 악센트를 쳐야 해요. 더블 스트로크의 둘째 음을 치면서 스틱을 들어 올리는 동작을 느린 템포에서 먼저 익히세요.")),
        "builtin.pataflafla": RudimentGuide(
            summary: String(localized: "16분음표 네 개 가운데 첫 음과 넷째 음에 플램을 붙인 패턴이에요. 넷째 음과 다음 박의 첫 음에서 플램이 연달아 나와요."),
            technique: String(localized: "본음은 계속 양손을 번갈아 치고 플램이 붙은 음만 높게 쳐요. 연달아 나오는 두 플램 사이에서 두 손의 높낮이를 빠르게 바꿔요."),
            practice: String(localized: "연달아 나오는 두 플램이 가장 어려워요. 그 두 음만 따로 천천히 반복한 뒤 전체를 잇고, 좌우 전환으로 왼손 시작도 연습하세요.")),
        "builtin.swiss-army-triplet": RudimentGuide(
            summary: String(localized: "플램을 친 손으로 한 번 더 치고 반대 손으로 한 번 치는 세 음 패턴이에요(RRL). 묶음마다 같은 손으로 시작해요."),
            technique: String(localized: "첫 음에만 플램과 악센트를 주고 뒤의 두 음은 낮게 쳐요. 셋째 음을 친 반대 손이 그대로 다음 플램의 장식음을 맡아요."),
            practice: String(localized: "Flam Accent와 소리는 비슷하지만 손 순서가 달라요. 좌우 전환으로 왼손 시작(LLR)도 연습하세요.")),
        "builtin.inverted-flam-tap": RudimentGuide(
            summary: String(localized: "플램 뒤의 탭(낮고 여린 음)을 반대 손으로 치는 Flam Tap의 변형이에요. 탭을 친 손이 곧바로 다음 플램의 본음을 쳐요."),
            technique: String(localized: "한 손이 장식음, 탭, 악센트를 연달아 쳐요. 낮은 두 음 뒤에 스틱을 빠르게 들어 올려 본음을 높게 쳐요."),
            practice: String(localized: "낮은 음에서 악센트로 올라가는 동작이 핵심이에요. 한 손씩 낮게 - 낮게 - 높게를 따로 연습하고, 좌우 전환으로 왼손 시작도 해 보세요.")),
        "builtin.flam-drag": RudimentGuide(
            summary: String(localized: "셋잇단음의 첫 음에 플램을 붙이고 둘째 음을 더블 스트로크로 치는 패턴이에요. 한 박을 플램 - 더블 - 탭(낮고 여린 음) 순서로 쳐요."),
            technique: String(localized: "플램은 높게, 가운데 더블 스트로크는 낮고 빠르게, 마지막 음은 낮게 쳐요. 더블 스트로크의 두 음이 셋잇단음 한 자리 안에 들어가야 해요."),
            practice: String(localized: "먼저 더블 스트로크 없이 플램 - 탭 - 탭 셋잇단음으로 치다가 둘째 음을 두 번으로 나누세요. 좌우 전환으로 왼손 시작도 연습하세요.")),

        // MARK: Drag rudiments
        "builtin.drag": RudimentGuide(
            summary: String(localized: "본음 바로 앞에 반대 손으로 작은 장식음 두 개를 붙이는 주법이에요. 모든 드래그 루디먼트의 기본이에요."),
            technique: String(localized: "장식음 두 개는 스틱을 낮게 두고 한 번에 가볍게 튀겨서 내요. 본음은 반대 손으로 또렷하게 쳐요."),
            practice: String(localized: "장식음 두 개가 본음에 바짝 붙어 있는지, 본음보다 작은지 들어 보세요. 느린 템포에서 간격부터 맞추세요.")),
        "builtin.single-drag-tap": RudimentGuide(
            summary: String(localized: "드래그 한 번 뒤에 악센트가 붙은 음을 하나 치는 패턴이에요. 악센트는 드래그가 아니라 그다음 음에 와요."),
            technique: String(localized: "드래그의 본음은 낮게, 그다음 음은 높게 쳐요. 악센트를 친 손이 스틱을 낮춰 다음 드래그의 본음을 쳐요."),
            practice: String(localized: "드래그의 본음이 박의 첫머리에, 악센트가 엇박(&)에 와요. 장식음은 박 바로 앞에 붙이고, 박이 밀리지 않게 메트로놈에 맞추세요.")),
        "builtin.double-drag-tap": RudimentGuide(
            summary: String(localized: "드래그 두 번 뒤에 악센트가 붙은 음을 하나 치는 셋잇단 패턴이에요. Single Drag Tap에 드래그를 하나 더한 모양이에요."),
            technique: String(localized: "두 드래그의 본음은 같은 손으로 낮게 치고 셋째 음은 반대 손으로 높게 쳐요. 장식음은 매번 반대 손이 쳐요."),
            practice: String(localized: "악센트가 셋잇단음의 셋째 음에 오는 점이 헷갈리기 쉬워요. 먼저 장식음 없이 낮게 - 낮게 - 높게로 박을 익히세요.")),
        "builtin.lesson-25": RudimentGuide(
            summary: String(localized: "드래그가 붙은 음, 낮은 음, 악센트를 차례로 치는 세 음 패턴이에요. 16분음표 두 개와 8분음표 하나의 리듬이에요."),
            technique: String(localized: "앞의 두 음은 낮게, 셋째 음은 높게 쳐요. 본음은 양손을 번갈아 치고 박마다 시작하는 손이 바뀌어요."),
            practice: String(localized: "먼저 장식음 없이 리듬을 정확히 만든 뒤 첫 음 앞에 장식음을 붙이세요. 장식음이 리듬을 밀어내지 않게 주의해요.")),
        "builtin.single-dragadiddle": RudimentGuide(
            summary: String(localized: "Single Paradiddle의 첫 음을 더블 스트로크로 바꾼 패턴이에요. 첫 자리에서 같은 손으로 빠르게 두 번 쳐요."),
            technique: String(localized: "첫 자리의 더블 스트로크는 첫 타에만 악센트를 주고 나머지 음은 모두 낮게 쳐요. 더블 스트로크의 두 음이 16분음표 한 자리 안에 들어가야 해요."),
            practice: String(localized: "먼저 Single Paradiddle을 치다가 첫 음만 두 번으로 나눠 보세요. 박마다 시작하는 손이 바뀌어요.")),
        "builtin.drag-paradiddle-1": RudimentGuide(
            summary: String(localized: "악센트 한 음 뒤에 드래그로 시작하는 Single Paradiddle을 붙인 패턴이에요. 한 묶음이 한 박 반이라 세 박에 두 묶음이 들어가요."),
            technique: String(localized: "첫 음은 높게 치고 뒤따르는 네 음은 낮게 쳐요. 악센트를 친 손이 그대로 드래그의 본음을 쳐요."),
            practice: String(localized: "8분음표 하나와 16분음표 네 개의 리듬을 먼저 장식음 없이 익히세요. 묶음마다 시작하는 손이 바뀌어요.")),
        "builtin.drag-paradiddle-2": RudimentGuide(
            summary: String(localized: "악센트 한 음과 드래그 한 번 뒤에 드래그로 시작하는 Single Paradiddle을 붙인 패턴이에요. 한 묶음이 두 박이에요."),
            technique: String(localized: "첫 음만 높게 치고 나머지는 낮게 쳐요. 악센트와 두 드래그의 본음, 이렇게 앞의 세 음을 모두 같은 손으로 쳐요."),
            practice: String(localized: "8분음표 두 개와 16분음표 네 개의 리듬을 먼저 장식음 없이 익히세요. 두 박마다 시작하는 손이 바뀌어요.")),
        "builtin.single-ratamacue": RudimentGuide(
            summary: String(localized: "드래그로 시작하는 빠른 세 음 뒤에 악센트로 끝나는 네 음 패턴이에요. 이름은 이 패턴의 소리를 흉내 낸 말이에요."),
            technique: String(localized: "셋잇단음 세 음은 낮게, 마지막 음은 높게 쳐요. 악센트를 친 손이 스틱을 낮춰 다음 묶음의 본음을 쳐요."),
            practice: String(localized: "Single Stroke Four와 같은 리듬이에요. 그 리듬을 먼저 익힌 뒤 첫 음 앞에 장식음을 붙이세요.")),
        "builtin.double-ratamacue": RudimentGuide(
            summary: String(localized: "Single Ratamacue 앞에 드래그를 하나 더 붙인 패턴이에요. 한 묶음이 한 박 반이라 세 박에 두 묶음이 들어가요."),
            technique: String(localized: "두 드래그의 본음은 같은 손으로 낮게 쳐요. 둘째 드래그에서 시작하는 빠른 세 음이 끝나면 마지막 음을 높게 쳐요."),
            practice: String(localized: "드래그 하나와 Single Ratamacue 하나로 나눠 세면 쉬워요. 묶음마다 시작하는 손이 바뀌어요.")),
        "builtin.triple-ratamacue": RudimentGuide(
            summary: String(localized: "Single Ratamacue 앞에 드래그를 두 개 더 붙인 패턴이에요. 앞의 두 드래그는 8분음표 간격으로 치고, 한 묶음이 두 박이에요."),
            technique: String(localized: "세 드래그의 본음을 모두 같은 손으로 낮게 치고 마지막 음만 높게 쳐요. 장식음은 매번 반대 손이 쳐요."),
            practice: String(localized: "드래그 세 번의 간격이 고른지 먼저 확인하세요. 두 박마다 시작하는 손이 바뀌어요.")),

        // MARK: Warm-ups and accent studies
        "builtin.eights-8-per-hand": RudimentGuide(
            summary: String(localized: "한 손으로 여덟 번씩 치고 손을 바꾸는 워밍업이에요. 한 손의 고른 소리와 지구력을 길러요."),
            technique: String(localized: "여덟 음의 스틱 높이와 소리 크기를 모두 같게 맞춰요. 쉬는 손은 낮게 내려 두어요."),
            practice: String(localized: "어깨와 팔에 힘이 들어가면 템포를 낮추세요. 손목으로만, 손가락으로만 번갈아 쳐 보는 것도 좋아요.")),
        "builtin.fours-4-per-hand": RudimentGuide(
            summary: String(localized: "한 손으로 네 번씩 치고 손을 바꾸는 워밍업이에요. 손이 자주 바뀌어 전환을 매끄럽게 만드는 연습이 돼요."),
            technique: String(localized: "네 음을 같은 높이로 치고, 손이 바뀌는 순간에도 음 사이의 간격이 벌어지거나 좁아지지 않게 해요."),
            practice: String(localized: "손이 바뀐 뒤의 첫 음이 튀지 않는지 들어 보세요. Eights (8 per hand)에 이어서 치면 좋은 워밍업 순서가 돼요.")),
        "builtin.doubles-in-8ths": RudimentGuide(
            summary: String(localized: "더블 스트로크를 8분음표로 느리게 치는 워밍업이에요. 더블 스트로크의 두 음을 하나씩 다듬을 때 써요."),
            technique: String(localized: "두 음 모두 손목으로 또렷하게 치고 크기를 같게 맞춰요. 이 템포에서는 둘째 음을 아직 반동에 맡기지 않아요."),
            practice: String(localized: "템포를 올리면서 둘째 음을 손가락으로 받쳐 주는 느낌을 찾으세요. 고르게 되면 Double Stroke Open Roll로 넘어가세요.")),
        "builtin.accent-on-1-16ths": RudimentGuide(
            summary: String(localized: "16분음표 네 개 가운데 첫 음(박의 첫머리)에 악센트를 주는 연습이에요. 손 순서는 RLRL LRLR이에요."),
            technique: sixteenthAccentTechnique,
            practice: sixteenthAccentPractice),
        "builtin.accent-on-e-16ths": RudimentGuide(
            summary: String(localized: "16분음표 네 개 가운데 둘째 음(e)에 악센트를 주는 연습이에요. 박의 첫머리는 낮게 치고 바로 다음 음을 세게 쳐요."),
            technique: sixteenthAccentTechnique,
            practice: sixteenthAccentPractice),
        "builtin.accent-on-16ths": RudimentGuide(
            summary: String(localized: "16분음표 네 개 가운데 셋째 음(&)에 악센트를 주는 연습이에요. 박과 박 사이 한가운데인 엇박에 악센트가 와요."),
            technique: sixteenthAccentTechnique,
            practice: sixteenthAccentPractice),
        "builtin.accent-on-a-16ths": RudimentGuide(
            summary: String(localized: "16분음표 네 개 가운데 넷째 음(a)에 악센트를 주는 연습이에요. 악센트를 친 손이 다음 박의 첫 음을 낮게 이어서 쳐요."),
            technique: sixteenthAccentTechnique,
            practice: sixteenthAccentPractice),
        "builtin.triplet-accents": RudimentGuide(
            summary: String(localized: "셋잇단음의 첫 음에 악센트를 주는 연습이에요. 박의 첫머리가 또렷해져 셋잇단음의 흐름을 익히기 좋아요."),
            technique: tripletAccentTechnique,
            practice: tripletAccentPractice),
        "builtin.accent-on-triplets": RudimentGuide(
            summary: String(localized: "셋잇단음의 둘째 음에 악센트를 주는 연습이에요. 악센트가 박의 첫머리 바로 뒤에 와요."),
            technique: tripletAccentTechnique,
            practice: tripletAccentPractice),
        "builtin.accent-on-a-triplets": RudimentGuide(
            summary: String(localized: "셋잇단음의 셋째 음에 악센트를 주는 연습이에요. 다음 박으로 넘어가기 직전에 악센트가 와요."),
            technique: tripletAccentTechnique,
            practice: tripletAccentPractice),
        "builtin.double-accents-1-2-16ths": RudimentGuide(
            summary: String(localized: "16분음표 네 개 가운데 첫째와 둘째 음에 연달아 악센트를 주는 연습이에요. 양손이 한 번씩 이어서 세게 쳐요."),
            technique: doubleAccentTechnique,
            practice: doubleAccentPractice),
        "builtin.double-accents-2-3-16ths": RudimentGuide(
            summary: String(localized: "16분음표 네 개 가운데 둘째와 셋째 음에 연달아 악센트를 주는 연습이에요. 박의 첫머리와 마지막 음은 낮게 쳐요."),
            technique: doubleAccentTechnique,
            practice: doubleAccentPractice),
        "builtin.double-accents-3-4-16ths": RudimentGuide(
            summary: String(localized: "16분음표 네 개 가운데 셋째와 넷째 음에 연달아 악센트를 주는 연습이에요. 박의 뒤쪽 절반이 세져요."),
            technique: doubleAccentTechnique,
            practice: doubleAccentPractice),
        "builtin.double-accents-1-4-16ths": RudimentGuide(
            summary: String(localized: "16분음표 네 개 가운데 첫째와 넷째 음에 악센트를 주는 연습이에요. 넷째 음과 다음 박 첫 음의 악센트를 같은 손으로 이어서 쳐요."),
            technique: doubleAccentTechnique,
            practice: doubleAccentPractice),
        "builtin.double-accents-1-2-triplets": RudimentGuide(
            summary: String(localized: "셋잇단음의 첫째와 둘째 음에 연달아 악센트를 주는 연습이에요. 셋째 음만 낮게 쳐요."),
            technique: doubleAccentTechnique,
            practice: doubleAccentPractice),
        "builtin.double-accents-2-3-triplets": RudimentGuide(
            summary: String(localized: "셋잇단음의 둘째와 셋째 음에 연달아 악센트를 주는 연습이에요. 박의 첫머리만 낮게 쳐요."),
            technique: doubleAccentTechnique,
            practice: doubleAccentPractice),
        "builtin.double-accents-1-3-triplets": RudimentGuide(
            summary: String(localized: "셋잇단음의 첫째와 셋째 음에 악센트를 주는 연습이에요. 가운데 음만 낮게 쳐서, 악센트가 박을 넘어 두 번씩 이어져요."),
            technique: doubleAccentTechnique,
            practice: doubleAccentPractice),
        "builtin.sextuplet-accents": RudimentGuide(
            summary: String(localized: "한 박을 여섯으로 나눈 6잇단음의 첫 음에 악센트를 주는 연습이에요. 박마다 시작하는 손이 바뀌어요."),
            technique: String(localized: "첫 음만 높게, 나머지 다섯 음은 낮고 고르게 쳐요. 박이 바뀔 때 같은 손으로 낮은 음과 악센트를 이어서 쳐요."),
            practice: String(localized: "여섯 음이 셋씩이나 둘씩 뭉치지 않게 고르게 채우세요. 느린 템포에서 하나부터 여섯까지 세며 시작하세요.")),
        "builtin.paradiddle-inversions": RudimentGuide(
            summary: String(localized: "두 박은 RLRR LRLL로, 다음 두 박은 더블 스트로크를 앞으로 옮긴 RRLR LLRL로 치는 연습이에요. 네 박이 한 바퀴예요."),
            technique: String(localized: "네 박 모두 첫 음에만 악센트를 줘요. 더블 스트로크의 자리가 바뀌어도 악센트의 자리와 음들의 간격은 그대로예요."),
            practice: String(localized: "손 순서가 바뀌는 셋째 박에서 걸리기 쉬워요. 뒤의 두 박만 따로 반복한 뒤 전체를 이으세요.")),
    ]
}
