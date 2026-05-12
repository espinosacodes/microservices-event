# Microservices Demo

A demo application with Java, Go, Javascript, Kafka and PostgresQL.

## Architecture

![Architecture diagram](architecture.png)

* A front-end web app in [Java](/vote) which lets you vote between Tacos and Burritos
* A [Kafka](https://bitnami.com/stack/kafka/helm) queue which collects new votes
* A [Golang](/worker) or worker which consumes votes from Kafka and stores them in PostgresQL
* A [PostgresQL](https://bitnami.com/stack/postgresql/helm) database
* A [Node.js](/result) webapp which shows the results of the voting in real time

## Run the demo application in Okteto

```
$ git clone https://github.com/okteto/microservices-demo
$ cd microservices-demo
$ okteto login
$ okteto deploy
```

## Develop on the Result microservice

```
$ okteto up result
```

## Develop on the Vote microservice

```
$ okteto up vote
```

## Develop on the Worker microservice

```
$ okteto up worker
$ make start
```

## Notes

The voting application only accepts one vote per client. It does not register votes if a vote has already been submitted from a client.

This isn't an example of a properly architected perfectly designed distributed app... it's just a simple
example of the various types of pieces and languages you might see (queues, persistent data, etc), and how to
deal with them in Okteto.

## Presentation

![Slide 1](docs/slides/slide-01.png)
![Slide 2](docs/slides/slide-02.png)
![Slide 3](docs/slides/slide-03.png)
![Slide 4](docs/slides/slide-04.png)
![Slide 5](docs/slides/slide-05.png)
![Slide 6](docs/slides/slide-06.png)
![Slide 7](docs/slides/slide-07.png)
![Slide 8](docs/slides/slide-08.png)
![Slide 9](docs/slides/slide-09.png)
![Slide 10](docs/slides/slide-10.png)
![Slide 11](docs/slides/slide-11.png)
![Slide 12](docs/slides/slide-12.png)
![Slide 13](docs/slides/slide-13.png)
![Slide 14](docs/slides/slide-14.png)
![Slide 15](docs/slides/slide-15.png)
![Slide 16](docs/slides/slide-16.png)
![Slide 17](docs/slides/slide-17.png)
![Slide 18](docs/slides/slide-18.png)
![Slide 19](docs/slides/slide-19.png)
![Slide 20](docs/slides/slide-20.png)
![Slide 21](docs/slides/slide-21.png)
![Slide 22](docs/slides/slide-22.png)
![Slide 23](docs/slides/slide-23.png)
![Slide 24](docs/slides/slide-24.png)
![Slide 25](docs/slides/slide-25.png)
![Slide 26](docs/slides/slide-26.png)
![Slide 27](docs/slides/slide-27.png)
![Slide 28](docs/slides/slide-28.png)
![Slide 29](docs/slides/slide-29.png)
![Slide 30](docs/slides/slide-30.png)

## Demo Video

[Watch the demo on YouTube](https://www.youtube.com/watch?v=55q0Re-2rv0)
