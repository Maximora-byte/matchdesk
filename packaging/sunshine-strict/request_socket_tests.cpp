#include "server_https.hpp"

#include <cassert>

class request_socket_fixture: public SimpleWeb::ServerBase<SimpleWeb::HTTPS> {
public:
  request_socket_fixture(): ServerBase(0) {}

  void verify_request_socket() {
    std::shared_ptr<Request> request;
    {
      boost::asio::io_context io;
      boost::asio::ssl::context context {boost::asio::ssl::context::tls_server};
      auto connection = create_connection(io, context);
      const auto session = std::make_shared<Session>(4096, connection);
      request = session->request;
      bool saw_socket = false;
      assert(request->visit_socket([&](const auto &socket) {
        saw_socket = &socket == connection->socket.get();
      }));
      assert(saw_socket);
    }

    bool saw_expired_socket = false;
    assert(!request->visit_socket([&](const auto &) { saw_expired_socket = true; }));
    assert(!saw_expired_socket);
  }

private:
  void accept() override {}
};

int main() {
  request_socket_fixture fixture;
  fixture.verify_request_socket();
}
