#include <assert.h>
#include <string.h>
#include <libxml/parser.h>
#include "MatchDeskPrivacyState.h"

static bool confirmed(const char *xml) {
    xmlDocPtr doc = xmlReadMemory(xml, (int)strlen(xml), NULL, NULL, XML_PARSE_NONET);
    assert(doc != NULL);
    bool result = MatchDeskPrivacyStateIsActive(xmlDocGetRootElement(doc));
    xmlFreeDoc(doc);
    return result;
}

int main(void) {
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
