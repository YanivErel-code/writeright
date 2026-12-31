import Foundation

/// Everyday words of English that lie one slip away from another everyday word ("fee" and "feel",
/// "hood" and "hold"). A model that was measured may put one of them in place of another
/// (`GrammarGuard.Kind.otherWord`); a word that is not here was typed because it was meant.
///
/// Made from the sentences written for the training of WriteRight's own models: the words that stand in
/// three of them and more, without names and trades, and only those with a neighbor. A plural is not
/// listed when the word itself is. Not here either: words that say who, when, how many or not
/// (`GrammarGuardData.meaningTurners`), of which an exchange turns the sentence round.
enum EverydayWords {
    static func contain(_ word: String) -> Bool {
        words.contains(word) || word.hasSuffix("s") && !word.hasSuffix("ss") && words.contains(String(word.dropLast()))
    }

    static let words: Set<String> = Set("""
    able across acts adapt adopt advice advise age ago agreed agrees ahead air alive alone along aloud among analysis
    analysts ants apart appeal appear apple applies apply are area arm around arrived arrives article ask asleep assumed
    assumes ate aunts awake away back backed backing bad bag bake baked baker baking ball band bank bar bare barn base based
    bat batch bath batter battery beach bear beat became become bed been bees began begin begun being believed believes bell
    belt bench bend bent best bet better bid big bike bill bird bit bite bitter black blamed blames blank block blocked boat
    body boil book boot booth border boring born boss both bother bought bowl box boy brake branch bread break breath
    breathe bright bring broke brother brought brunch brush build built buried burn burned bus buses busy butter cab cable
    cafe cake call calling calm calming came camp car card care carried carrier carries cart case cash cast cat cause cell
    cent chain chair chance change changed changing charge charged charger chart chat check cheek chess chest choir church
    city clean cleaned cleaner clear cleared clearer click clock closed closer closest closet closing cloud coach coal
    coarse coast coat coin cold come comfortable comfortably complain complaint complement compliment contact contest
    context contract cook cool copied copies corn cost couch cough could counted counter country counts county course cover
    crash crashed crashes crates crew cross crowd crown cup cut dad dam data date dawn day dead deal dear debit debt decade
    decide desert designed designer desk dessert die died diet dig diner dinner dirt disk does dog doing done dose drain
    draw drawn drew dried drive driven driver drove dry drying due dug dying each early earn earned east easy eat eating
    edit either email end ending enter even event every exist exit expand expend expired expires extend eyes face fact fail
    failed failing fair fall falling fan far farm farmer fast fed fee feed feel feet fell felt fever few fewer field fifth
    fifty fight file filed filing fill filled filling film find finding fine fined finished finishes fire firm fit fix fixed
    fixes fixing flag flat flew flight flood floor flour flow flower flu fly flying folks font food foot for forget forgot
    form former fort free freezer freezes front frost full fun funding funds fur game gap garage garbage gas gate gave
    gentle gently get giant give given glass glove goal goat god gold golf gone good got grab grandma grandpa grant grass
    great grew gross ground grow grown guess guest guided guides had hair half halfway hall hallway hand handed handled
    handles hang hanging hard has hat hate hated have head header heading heal hear heard hearing heart heat heated heater
    heating heel height held hell help helped helper here hid hide hiding hill hire hired hiring hit hold hole home hood
    hook hop hope horse host hot hour house how hung hunt hurt ice idea ideal ill imported importer included includes
    installed installer invited invites issued issues its joked jokes kid kind king knee knew knot know known lab lack lake
    lamb lamps land lane laps last lasted late later launch law lawyer lay layer laying lazy lead leading leaf leak leaking
    leaky lean learn learned lease leash leave leaving led left legs lend lent lid lie life lift lifted light lighting
    lightning like liked line lined link list listed listen lit live lived load loading loaf loan lock locked long look
    looked loop loose lose losing loss lost lot loud love loved low lower luck lunch lying mad made mail main major make
    maker male man managed manager manages many map mark marked market mask master mat match math matter may mayor meal mean
    meant measured measures meat medal meet mess met metal mile milk mill mind mine miss mode model month mood moon mother
    mouth move moved movers movie mud must named names nearly neither net new newer next nice niece night noise noisy noon
    nor note noted noticeable noticeably odd oil old older olives once orange order other oven over owe owl own owned owner
    pack packed packing page pager paid pain paint painted painting pair pale palm pants paper park parked parking part
    particle party pass passed passes past paste patch path paws pay paying peace peaks pear pen per pets phase phone phrase
    pick picked picking pie pile pill pipe place placed plain plan plane planet planned plant planted plate play played
    players playing please point pointed police policy polite pool poor port post posted poster pot pour practiced practices
    press price pricey prince print printed printer printing prizes promised promises proof properly property provided
    provides pull put quick quiet quit quite quiz quote quoted race railing rain rained raining rainy raise raised raising
    ran ranch rang range rare rash rat rate raw ray reach reached reaches read ready real record red refused refuses
    released releases relief relies reminded reminder remote rent reset rest rewrite rewrote rice rich rid ride right ring
    ripe rise rising risk river road rode role roll roof room root rose round router routes row rude rug ruined ruins rule
    run rush sad safe safely safety said sail sale salt same sample sand sang sat save saved saving saw say saying scan
    scare scared scarf scene scent scheduled scheduler scope score screw sea seal seat see seeds seem seen self selling send
    sending senior sensor sent series served server serves set setting shade shake shaking shape shaped share shared sharing
    sharp sheep sheet shelf shell shift ship shipped shipping shirt shoe shook shoot shop shopped shopping short shorten
    shorter shot shout show showed shower shown shut sick side sighed sign signed simple simply sing sink sit site sitting
    size skin skip skipped sky sleep sleepy slow slowed slower small smell smile smoke snored snow soap sock sofa soft soil
    sold solid some son song soon sore sort soup south space spam spare speak speed spell spelling spend spending spent
    spice spicy spoke spoon spot spring sprinted stable stage staging stairs stand stared stars started starter state statue
    status stay stayed staying steak steal steam steel steep step stepped stick still stock stole stone stopped stopping
    store stored stories storm story stove stranger string strong stronger struck studied studies style suit suite sum sun
    super supper supplier supplies sure survived survives swam swear sweet swelling swim swing sword table tablet tail taken
    takes taking talk talking tall taller tank task tasted tasting tax taxes taxi tea teach teacher teaches team tear tech
    tee teeth tell teller tend tent tenth terms terrible terribly test tested testing text texted thank that the theme there
    these thick thin thing think this thorough those though thought threw through throw thrown tie tied till time tip tire
    tired told tone too took tool top tore touch touched touches tough tour towed towel tower town track tracked tracker
    trail trailing train training trash tray tree trial trick tried tries trim trip truck true trunk try type typed typo
    used user uses using very voted voters votes wait waited waiter waiting wake waking walk walking wall want wanted war
    warm warmed warmer warn warned wash wasted watch watched watches water wave waved way weak wear web week weigh weight
    well went were west wet what wheel where while white who whole whose why wide widow wife win wind window wine wire wish
    woke woman women won wood word wording wore work worked worker working worried worries worse worst would write writing
    wrote yet
    """.split(whereSeparator: \.isWhitespace).map(String.init))
}
