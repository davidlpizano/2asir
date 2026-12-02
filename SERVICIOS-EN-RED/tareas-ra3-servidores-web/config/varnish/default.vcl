vcl 4.1;

backend default {
    .host = "192.168.10.20";
    .port = "80";
    .connect_timeout = 3s;
    .first_byte_timeout = 10s;
    .between_bytes_timeout = 5s;
}

sub vcl_recv {
    if (req.http.Host ~ "^(web-apache\.asir\.lan|192\.168\.10\.20)(:[0-9]+)?$") {
        set req.http.Host = "web-apache.asir.lan";
    }
}

sub vcl_backend_response {
    if (beresp.ttl <= 0s && beresp.http.Cache-Control !~ "no-cache|no-store|private") {
        set beresp.ttl = 120s;
    }
}

sub vcl_deliver {
    if (obj.hits > 0) {
        set resp.http.X-Cache = "HIT";
    } else {
        set resp.http.X-Cache = "MISS";
    }
}
