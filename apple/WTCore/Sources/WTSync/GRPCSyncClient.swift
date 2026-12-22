import Connect
import ConnectNIO
import Dispatch
import WTConnect
import WTProto

final class GRPCSyncClient: Setlog_V1_SyncServiceClientInterface {
    private let http: NIOHTTPClient
    private let client: Setlog_V1_SyncServiceClient

    init(origin: String) {
        http = NIOHTTPClient(host: origin, timeout: 15)
        client = Setlog_V1_SyncServiceClient(client: ProtocolClient(
            httpClient: http,
            config: ProtocolClientConfig(host: origin, networkProtocol: .grpc, codec: ProtoCodec())
        ))
    }

    deinit {
        DispatchQueue.global().asyncAfter(deadline: .now() + 1) { [http] in
            withExtendedLifetime(http) {}
        }
    }

    func push(
        request: Setlog_V1_PushRequest,
        headers: Connect.Headers
    ) async -> ResponseMessage<Setlog_V1_PushResponse> {
        await client.push(request: request, headers: headers)
    }

    func pull(
        request: Setlog_V1_PullRequest,
        headers: Connect.Headers
    ) async -> ResponseMessage<Setlog_V1_PullResponse> {
        await client.pull(request: request, headers: headers)
    }
}
