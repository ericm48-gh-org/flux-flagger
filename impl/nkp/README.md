# NKP Specifics:

# Changes
- 19-Nov-2026:  -Updated.
- 12-Aug-2026:  -Initial Commit

## Assumptions/Pre-Requesites:

1) Current NKP Cluster (> v2.18.0) setup.  
2) FULL Access to NKP Mgmt-Cluster via KubeConfig file.
3) Flagger & Target App [ petclinic ] will be installed on mgmt-cluster for illustrative purposes only.  This is not a production configuration.   This is to allow ease of access to Prometheus Metrics, etc.
4) K8s-CLI [ kubectl ], version >1.35 installed, operational.
5) KNS-CLI [ Kubernetes Namespace Utility ] installed, operational.
6) kubectl commands are often aliased by `k`.
7) K9s version > 1.50.x installed, operational.
8) Some commands & paths below will vary based off of your implementation.  Below are mine based off of an NKP-v2.18.1 implementation.
9) When petclinic is deployed it takes approximately 60-65 seconds for the application to start.  The default deployment consists of 2 replicas.

Below are steps to setup a Flagger Deployment on the NKP-Managment Cluster.  This deployment configuration is setup by default to have Auto-Approve On, and will proceed with the deployment without a Human-in-the-Loop.  There are steps in this flow to make the Deployment-Approval Manual by intercepting the Approval-Gate.

## Steps:

01) Setup kubectl access to mgmt-cluster (example):

```
export KUBECONFIG='/home/ubuntu/nkp.conf'
```

02) Add Flagger Helm repo:
```
helm repo add flagger https://flagger.app
```

03) Update helm repo:
```
helm repo update
```

04) Helm install Flagger to `kommander` namespace. [ Yes, it has to be kommander NS to have Prometheus reachable ]:
```
helm upgrade -i flagger flagger/flagger \
--namespace kommander \
--set cmd.timeout=30m \
--set metricsServer=http://kube-prometheus-stack-prometheus:9090  
```
If you need to remove Flagger, use:
```
helm -n kommander  uninstall flagger
```

05) Verify Flagger started, check Flagger logs:
```
k -n kommander logs deploy/flagger -f | jq .msg
```
You should see activity.


06) Create the `test` namespace:
```
k create ns test
```

07) Set the default kubernetes namespace to `test`:
```
kns test
```

08) Helm Install the Flagger-LoadTester [ your timeout can vary, below is suggested ]:
```
helm upgrade -i flagger-loadtester flagger/loadtester \
--namespace=test \
--set cmd.timeout=1h
```

If you need to uninstall Flagger-LoadTester, use:
```
helm -n test uninstall flagger-loadtester 
```

09) Clone This Repo:
```
git clone https://github.com/ericm48-gh-org/flux-flagger.git
```
The next steps below are from folders in the above repo.

10) Apply the CRD:

from ./flux-flagger/crd:
```
k apply -f ./crd-traefik-ingressroute.yaml
```

11) Apply the Webhook: 

from ./flux-flagger/impl/nkp/policies:
```
k apply -f ./network-policy-kommander-flux-allow-webhooks.yaml
```

12) Apply the HPA for spring-cloud-petclinic:

from ./flux-flagger/impl/nkp/spring-cloud-petclinic:
```
k apply -f ./hpa-spring-cloud-petclinic-service.yaml
```

13) Deploy the Initial Version of spring-cloud-petclinic: 

from ./flux-flagger/impl/nkp/spring-cloud-petclinic:
```
k apply -f ./deployment-spring-cloud-petclinic-service.yaml
```

Once the deployment completes, you should see 1 Deployment with 2 Replicas.  You can monitor the log files of the pods via K9s.  Again, it takes about 60-65 seconds for the application to startup, and become ready.

14) Spin up an instance of NetShoot [ pod ]:
```
k run netshoot -it --image=nicolaka/netshoot -- bash # Initial Access
```

15) On subsequent access, netshoot is ready, simply exec into it:
```
k exec netshoot -it  -- bash                         # Subsequent Access
```

16) Deploy the Canary Blue/Green Deployment:

from ./flux-flagger/impl/nkp/spring-cloud-petclinic:
```
k apply -f ./canary-spring-cloud-petclinic-service-bg.yaml
```

Once deployed, you should see 3 services for petclinic + 1 for flagger-loadtester:
```
k get svc
```

Should look something like:
```
NAME                                     TYPE        CLUSTER-IP       EXTERNAL-IP   PORT(S)    AGE
flagger-loadtester                       ClusterIP   10.110.249.152   <none>        80/TCP     21h
spring-cloud-petclinic-service           ClusterIP   10.105.45.26     <none>        8080/TCP   21h
spring-cloud-petclinic-service-canary    ClusterIP   10.102.183.171   <none>        8080/TCP   21h
spring-cloud-petclinic-service-primary   ClusterIP   10.107.166.185   <none>        8080/TCP   21h
```

17) Monitor the Flagger Logs, you should see it pick up the canary for spring-cloud-petclinic:
```
k -n kommander logs deployment/flagger -f | jq .msg
```

18) Monitor K8s Events:
```
k get events
```

19) Monitor the status of the Canary, wait for it to become ready:
```
k describe canaries.flagger.app spring-cloud-petclinic-service
```

20) Check application instances, versions.  From Netshoot, issue the curl command:

Initial:
```
curl -s http://spring-cloud-petclinic-service.test:8080/actuator/health | grep applicationVersion                       # Initial Instance
```
Canary:
```
curl -s http://spring-cloud-petclinic-service-canary.test:8080/actuator/health	| grep applicationVersion		                # Canary Instance
```
Primary:
```
curl -s http://spring-cloud-petclinic-service-primary.test:8080/actuator/health	| grep applicationVersion		               # Primary Instance
```


21) IMPORTANT!!! If you wish to control the deployment, (otherwise AutoDeploy will complete it), Wait for the Canary to become available.  Check the status of the Flagger Deployment gate. From Netshoot, issue the curl command:
```
curl -d '{"name": "spring-cloud-petclinic-service", "namespace": "test"}' http://flagger-loadtester.test/gate/check
```
The return value will vary depending on the state that it was last left.  If it returns 'Forbidden' the gate was already closed.

22) If the gate was not already Closed, [ meaning you got something OTHER THAN 'Forbidden' in step above) Close the Gate.  From Netshoot, issue the curl command:
```
curl -d '{"name": "spring-cloud-petclinic-service", "namespace": "test"}' http://flagger-loadtester.test/gate/close
```

23) Check the status of the Flagger Deployment gate Again. From Netshoot, issue the curl command:
```
curl -d '{"name": "spring-cloud-petclinic-service", "namespace": "test"}' http://flagger-loadtester.test/gate/check
```
This time you should get 'Forbidden'.  


24) Trigger a New Deployment.  Change the version of spring-cloud-petclinic image:
```
k -n test set image deployment/spring-cloud-petclinic-service \
spring-cloud-petclinic-service=ghcr.io/ericm48-gh-org/spring-cloud-petclinic-service:3.0.18-RELEASE
```

25) Monitor the Flagger Logs, you should see it pick up the canary for spring-cloud-petclinic:
```
k -n kommander logs deployment/flagger -f | jq .msg
```

This can take a few seconds [ 15-30 ] to get started, especially for the very first time.  You should see where the Canary has detected the image-change, and start the deployment-iterations [ The below run was configured for 10, the default is 3 ].  

26) Monitor the Flagger Log.  
Below is what the flagger log shows for a successful new image deployment with 10 iterations. [ Longer Version ]:

```
Line  Message
===============================================================================
#01   "Starting canary analysis for spring-cloud-petclinic-service.test"
#02   "Pre-rollout check smoke-test passed"
#03   "Advance spring-cloud-petclinic-service.test canary iteration 1/10"
#04   "Advance spring-cloud-petclinic-service.test canary iteration 2/10"
#05   "Advance spring-cloud-petclinic-service.test canary iteration 3/10"
#06   "Advance spring-cloud-petclinic-service.test canary iteration 4/10"
#07   "Advance spring-cloud-petclinic-service.test canary iteration 5/10"
#08   "Advance spring-cloud-petclinic-service.test canary iteration 6/10"
#09   "Advance spring-cloud-petclinic-service.test canary iteration 7/10"
#10   "Advance spring-cloud-petclinic-service.test canary iteration 8/10"
#11   "Advance spring-cloud-petclinic-service.test canary iteration 9/10"
#12   "canary deployment spring-cloud-petclinic-service.test not ready: waiting for rollout to finish: 3 of 4 (readyThreshold 100%) updated replicas are available"
#13   "Advance spring-cloud-petclinic-service.test canary iteration 10/10"
#14   "HorizontalPodAutoscaler v2 spring-cloud-petclinic-service-primary.test updated"
#15   "Halt spring-cloud-petclinic-service.test advancement waiting for promotion approval manual-gate-4-prod"
```

27) Once you see the message that the deployment is waiting for approval (#15 Above).  Looks something like:
'Halt spring-cloud-petclinic-service.test advancement waiting for promotion approval manual-gate-4-prod',
Open the gate.  From Netshoot, issue the curl command:

```
curl -d '{"name": "spring-cloud-petclinic-service", "namespace": "test"}' http://flagger-loadtester.test/gate/open
```

28) Check the status of the Flagger Deployment Gate Again.  From Netshoot, issue the curl command:
```
curl -d '{"name": "spring-cloud-petclinic-service", "namespace": "test"}' http://flagger-loadtester.test/gate/check
```
Depending on the timing of the Deployment, you may see either "Approved" or "OK".  Auto-Approval is set to True, so sometimes it will auto-approve before you can Approve it.

29) Regardless of the status above, Approve the Gate.  From Netshoot, issue the curl command:
```
curl -d '{"name": "spring-cloud-petclinic-service", "namespace": "test"}' http://flagger-loadtester.test/gate/approve
```

30) Check the status of the Flagger Deployment Gate Again.  From Netshoot, issue the curl command:
```
curl -d '{"name": "spring-cloud-petclinic-service", "namespace": "test"}' http://flagger-loadtester.test/gate/check
```
This time you should see "Approved".

31) Monitor the Flagger Logs, and the deployments.   In a few seconds, [ 15 -30 ], You should see something like:
```

Line  Message
===============================================================================
#16   "Confirm-promotion check manual-gate-4-prod passed"
#17   "Copying spring-cloud-petclinic-service.test template spec to spring-cloud-petclinic-service-primary.test"
#18   "Promotion completed! Scaling down spring-cloud-petclinic-service.test"
```

32) If you wish to do a subsequent deployment, that YOU CONTROL ( ie Not Auto-Approved), You must first Close the Gate.  From Netshoot issue the curl command:
```
curl -d '{"name": "spring-cloud-petclinic-service", "namespace": "test"}' http://flagger-loadtester.test/gate/close
```

33) Verify the Gate is Closed.  From Netshoot, issue the curl command:
```
curl -d '{"name": "spring-cloud-petclinic-service", "namespace": "test"}' http://flagger-loadtester.test/gate/check
```

You should see 'Forbidden'.  

34) If you see 'Forbidden', the gate is closed, and you are ready to perform a subsequent deployment starting at Step #24 above.  Do this by changing the image version again, and repeating the steps following it.


A couple things to call-out:

Flagger-API Return Status:
* The Flagger-API return status' are not consistent.  For some you will receive a 200-OK, some you will receive a message like 'Approved' or 'Forbidden'.  Others you will simply receive nothing.  That is why there are a lot of checking/double-checking the status of the gate to control the deployments.

From log-entries:

* Line #12, #14: The HPA kicked-in on iteration #9, for cpu-pressure.
* Line #15: Deployment is waiting on Approval.
* Line #16: Approval is Received.
* Line #17: New Deployment is Copied over to Primary Instance.
* Line #18: New Deployment is COMPLETED, main instanced scaled to Zero.


## Clean-Up:
Below are the steps to delete the main components for the canary:  

Delete deployment spring-cloud-petclinic:
```
k delete -f deployment-spring-cloud-petclinic-service.yaml
```

Delete canary spring-cloud-petclinic:
```
k delete -f canary-spring-cloud-petclinic-service-bg.yaml
```

Delete hpa spring-cloud-petclinic:
```
k delete -f hpa-spring-cloud-petclinic-service.yaml
```

Delete flagger-load-tester:
```
helm -n test uninstall flagger-loadtester 
```

It is up to you if you want to delete:
* CRD
* Policy Changes
