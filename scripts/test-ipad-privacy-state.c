#include <assert.h>
#include <string.h>
#include <libxml/parser.h>
#include "MatchDeskPrivacyState.h"

static bool matches(const char *xml, bool (*evaluate)(xmlNodePtr)) {
    xmlDocPtr doc = xmlReadMemory(xml, (int)strlen(xml), NULL, NULL, XML_PARSE_NONET);
    assert(doc != NULL);
    bool result = evaluate(xmlDocGetRootElement(doc));
    xmlFreeDoc(doc);
    return result;
}

static bool confirmed(const char *xml) {
    return matches(xml, MatchDeskPrivacyStateIsActive);
}

static bool strict(const char *xml) {
    return matches(xml, MatchDeskPrivacyPolicyIsStrict);
}

static bool launch_admitted(xmlNodePtr root) {
    return MatchDeskPrivacySessionURL(root, BAD_CAST "gamesession") != NULL;
}

static bool resume_admitted(xmlNodePtr root) {
    return MatchDeskPrivacySessionURL(root, BAD_CAST "resume") != NULL;
}

#define ACTIVE "<MatchDeskPrivacyState>active</MatchDeskPrivacyState>"
#define LAUNCH "<gamesession>1</gamesession>"
#define URL(value) "<sessionUrl0>" value "</sessionUrl0>"

int main(void) {
    assert(strict("<root><MatchDeskPrivacyPolicy>strict</MatchDeskPrivacyPolicy></root>"));
    assert(!strict("<root/>"));
    assert(!strict("<root><MatchDeskPrivacyPolicy>strict</MatchDeskPrivacyPolicy><MatchDeskPrivacyPolicy/></root>"));
    assert(confirmed("<root><MatchDeskPrivacyState>active</MatchDeskPrivacyState></root>"));
    assert(!confirmed("<root/>"));
    assert(!confirmed("<root><MatchDeskPrivacyState/></root>"));
    assert(!confirmed("<root><MatchDeskPrivacyState>inactive</MatchDeskPrivacyState></root>"));
    assert(!confirmed("<root><MatchDeskPrivacyState>Active</MatchDeskPrivacyState></root>"));
    assert(!confirmed("<other><MatchDeskPrivacyState>active</MatchDeskPrivacyState></other>"));
    assert(!confirmed("<root><MatchDeskPrivacyState> active </MatchDeskPrivacyState></root>"));
    assert(!confirmed("<root><other><MatchDeskPrivacyState>active</MatchDeskPrivacyState></other></root>"));
    assert(!confirmed("<root><MatchDeskPrivacyState><value>active</value></MatchDeskPrivacyState></root>"));
    assert(!confirmed("<root><MatchDeskPrivacyState>active</MatchDeskPrivacyState><MatchDeskPrivacyState>active</MatchDeskPrivacyState></root>"));
    assert(matches("<root>" ACTIVE LAUNCH URL("rtsp://pc.local:48010") "</root>", launch_admitted));
    assert(matches("<root>" ACTIVE "<resume>1</resume>" URL("rtspenc://[fd00::5]:65535") "</root>", resume_admitted));
    assert(!matches("<root>" ACTIVE LAUNCH "</root>", launch_admitted));
    assert(!matches("<root>" ACTIVE LAUNCH URL("rtsp://pc.local") "</root>", launch_admitted));
    assert(!matches("<root>" ACTIVE LAUNCH URL("rtsp://:48010") "</root>", launch_admitted));
    assert(!matches("<root>" ACTIVE LAUNCH URL("rtsp://user@pc.local:48010") "</root>", launch_admitted));
    assert(!matches("<root>" ACTIVE LAUNCH URL("rtsps://pc.local:48010") "</root>", launch_admitted));
    assert(!matches("<root>" ACTIVE LAUNCH URL("rtsp://pc.local:0") "</root>", launch_admitted));
    assert(!matches("<root>" ACTIVE LAUNCH URL("rtsp://pc.local:65536") "</root>", launch_admitted));
    assert(!matches("<root>" ACTIVE LAUNCH URL("rtsp://pc.local:48010/path:9") "</root>", launch_admitted));
    assert(!matches("<root>" ACTIVE LAUNCH URL("rtsp://pc.local:48010") URL("rtsp://pc.local:48010") "</root>", launch_admitted));
    assert(!matches("<root>" ACTIVE LAUNCH LAUNCH URL("rtsp://pc.local:48010") "</root>", launch_admitted));
    assert(!matches("<root>" ACTIVE "<gamesession>2</gamesession>" URL("rtsp://pc.local:48010") "</root>", launch_admitted));
    assert(!matches("<root>" ACTIVE "<resume> 1 </resume>" URL("rtsp://pc.local:48010") "</root>", resume_admitted));
    assert(!matches("<root>" LAUNCH URL("rtsp://pc.local:48010") "</root>", launch_admitted));
    return 0;
}
