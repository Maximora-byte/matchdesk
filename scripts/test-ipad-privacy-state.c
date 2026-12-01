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
    return 0;
}
